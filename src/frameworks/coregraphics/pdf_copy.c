/* CGPDFContext: a page of another file put into this one as a form, with
 * the objects it uses. */
#include <stdlib.h>
#include <string.h>

#include "pdf_draw.h"
#include "pdf_write.h"

/* What a file's objects are called here. */
struct pdf_copied {
    struct pdf_copied *next;
    struct pdf_document *doc;
    int *numbers;                         /* by the file's own, 0 for one not used yet */
    int *waiting;                         /* the file's numbers, to be written */
    size_t wait, room;
    struct pdf_form { struct pdf_form *next; const struct pdf_dictionary *page; int object; } *forms;
};
void pdf_out_free_copied(struct pdf_output *o) {
    while (o->copied) {
        struct pdf_copied *f = o->copied;
        o->copied = f->next;
        while (f->forms) {
            struct pdf_form *form = f->forms;
            f->forms = form->next;
            free(form);
        }
        pdf_document_release(f->doc);
        free(f->numbers), free(f->waiting), free(f);
    }
}
static struct pdf_copied *file(struct pdf_output *o, struct pdf_document *doc) {
    for (struct pdf_copied *f = o->copied; f; f = f->next) if (f->doc == doc) return f;
    struct pdf_copied *f = calloc(1, sizeof *f);
    int *numbers = calloc(doc->xref_count + 1, sizeof *numbers);
    if (!f || !numbers) { free(f), free(numbers); return NULL; }
    f->doc = doc, f->numbers = numbers;
    atomic_fetch_add(&doc->refs, 1);
    f->next = o->copied;
    return o->copied = f;
}

static void put_name(struct pdf_text *t, const char *name) {
    pdf_put(t, "/", 1);
    for (const unsigned char *p = (const unsigned char *)name; *p; p++)
        if (*p <= ' ' || *p > '~' || *p == '#' || pdf_is_delimiter(*p)) pdf_print(t, "#%02X", *p);
        else pdf_put(t, p, 1);
}
static void put_value(struct pdf_output *o, struct pdf_copied *f, struct pdf_text *t, struct pdf_object v, int depth);
static void put_entries(struct pdf_output *o, struct pdf_copied *f, struct pdf_text *t, const struct pdf_dictionary *d, bool stream, int depth) {
    for (size_t i = 0; i < d->count; i++) {
        const char *key = d->entries[i].key;
        /* The rest of the file hangs on these. */
        if (!strcmp(key, "Parent") || !strcmp(key, "StructParent") || !strcmp(key, "StructParents") || (stream && !strcmp(key, "Length"))) continue;
        put_name(t, key);
        pdf_put(t, " ", 1);
        put_value(o, f, t, d->entries[i].value, depth + 1);
    }
}
static void put_value(struct pdf_output *o, struct pdf_copied *f, struct pdf_text *t, struct pdf_object v, int depth) {
    if (depth > 64) v.type = PDF_NULL;
    switch ((int)v.type) {
    case PDF_BOOLEAN: pdf_print(t, v.boolean ? "true " : "false "); break;
    case PDF_INTEGER: pdf_print(t, "%ld ", v.integer); break;
    case PDF_REAL: pdf_reals(t, 1, &v.real); break;
    case PDF_NAME: put_name(t, v.name); pdf_put(t, " ", 1); break;
    case PDF_STRING:
        pdf_put(t, "<", 1);
        for (size_t i = 0; i < v.string->length; i++) pdf_print(t, "%02X", v.string->bytes[i]);
        pdf_put(t, ">", 1);
        break;
    case PDF_ARRAY:
        pdf_put(t, "[", 1);
        for (size_t i = 0; i < v.array->count; i++) put_value(o, f, t, v.array->items[i], depth + 1);
        pdf_put(t, "]", 1);
        break;
    case PDF_DICTIONARY:
        pdf_print(t, "<<");
        put_entries(o, f, t, v.dictionary, false, depth);
        pdf_print(t, ">>");
        break;
    case PDF_REFERENCE: {
        int n = v.reference.number;
        if (n <= 0 || (size_t)n >= f->doc->xref_count) { pdf_print(t, "null "); break; }
        if (!f->numbers[n]) {
            if (f->wait == f->room) {
                int *more = realloc(f->waiting, (f->room * 2 + 16) * sizeof *more);
                if (!more) { pdf_print(t, "null "); break; }
                f->waiting = more, f->room = f->room * 2 + 16;
            }
            f->numbers[n] = pdf_out_object(o);
            f->waiting[f->wait++] = n;
        }
        pdf_print(t, "%d 0 R ", f->numbers[n]);
        break;
    }
    default: pdf_print(t, "null "); break;
    }
}
static void write_waiting(struct pdf_output *o, struct pdf_copied *f) {
    while (f->wait) {
        int n = f->waiting[--f->wait], object = f->numbers[n];
        struct pdf_object v = pdf_resolve(f->doc, (struct pdf_object){PDF_REFERENCE, .reference = {n, f->doc->xref[n].generation}});
        struct pdf_text t = {0};
        if (v.type == PDF_STREAM) {
            const struct pdf_stream *s = v.stream;
            bool undone = f->doc->crypt && pdf_stream_names_crypt(s);
            enum pdf_format format = PDF_RAW;
            size_t length = s->length;
            uint8_t *bytes = undone ? pdf_stream_bytes(s, &length, &format) : malloc(s->length + 1);
            if (!bytes) length = 0;
            else if (!undone) {
                if (length) memcpy(bytes, s->raw, length);
                if (f->doc->crypt && s->number) length = pdf_decrypt(f->doc->crypt, s->number, s->generation, "StmF", bytes, length);
            }
            struct pdf_dictionary kept = *s->dictionary;
            struct pdf_entry *entries = undone ? calloc(kept.count + 1, sizeof *entries) : NULL;
            if (entries) {
                size_t count = 0;
                for (size_t i = 0; i < kept.count; i++)
                    if (strcmp(kept.entries[i].key, "Filter") && strcmp(kept.entries[i].key, "DecodeParms")) entries[count++] = kept.entries[i];
                kept.entries = entries, kept.count = count;
                if (format != PDF_RAW) pdf_print(&t, format == PDF_JPEG ? "/Filter /DCTDecode " : "/Filter /JPXDecode ");
            }
            put_entries(o, f, &t, &kept, true, 0);
            free(entries);
            pdf_out_raw_stream(o, object, t.bytes ? t.bytes : "", bytes, length);
            free(bytes);
        } else {
            put_value(o, f, &t, v, 0);
            pdf_out_write(o, object, &t);
            const char *type = v.type == PDF_DICTIONARY ? pdf_get_name(v.dictionary, "Type") : NULL;
            if (type && !strcmp(type, "OCG")) {
                pdf_print(&o->groups, "%d 0 R ", object);
                if (pdf_is_off(v.dictionary)) pdf_print(&o->groups_off, "%d 0 R ", object);
            }
        }
        free(t.bytes);
    }
}

int pdf_out_page_form(struct pdf_output *o, const struct pdf_page *page) {
    struct pdf_copied *f = file(o, page->doc);
    if (!f) return 0;
    for (const struct pdf_form *form = f->forms; form; form = form->next) if (form->page == page->dictionary) return form->object;
    size_t n;
    uint8_t *content = pdf_page_content(page->dictionary, &n);
    struct pdf_text d = {0};
    int object = pdf_out_object(o);
    struct pdf_object resources = pdf_inherited(page->dictionary, "Resources"), group = pdf_get(page->dictionary, "Group");
    pdf_print(&d, "/Type /XObject /Subtype /Form /BBox ");
    pdf_box(&d, pdf_page_box(page, 0));
    pdf_print(&d, " /Resources ");
    put_value(o, f, &d, resources.type == PDF_DICTIONARY ? resources : (struct pdf_object){PDF_DICTIONARY, .dictionary = &(struct pdf_dictionary){0}}, 0);
    if (group.type == PDF_DICTIONARY) pdf_print(&d, " /Group "), put_value(o, f, &d, group, 0);
    pdf_out_stream(o, object, d.bytes, content ? content : (uint8_t *)"", content ? n : 0);
    pdf_out_resource(o, PDF_XOBJECT, object);
    free(d.bytes), free(content);
    write_waiting(o, f);
    struct pdf_form *form = malloc(sizeof *form);
    if (form) *form = (struct pdf_form){f->forms, page->dictionary, object}, f->forms = form;
    return object;
}
