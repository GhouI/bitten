/* MIDI as CoreMIDI carries it: lists of packets of bytes (MIDI 1.0), and
 * lists of packets of words, the Universal MIDI Packet (midi_events.c turns
 * one into the other). */
#ifndef BITTEN_MIDI_H
#define BITTEN_MIDI_H
#include <stddef.h>
#include <stdint.h>

enum { MIDI_BYTES = 0, MIDI_1_UP = 1, MIDI_2_0 = 2 }; /* MIDIProtocolID, and 0 for packet lists */
#pragma pack(push, 4)
struct packet { uint64_t time; uint16_t length; uint8_t data[256]; };
struct packet_list { uint32_t count; struct packet packet[1]; };
struct event_packet { uint64_t time; uint32_t count; uint32_t words[64]; };
struct event_list { int32_t protocol; uint32_t count; struct event_packet packet[1]; };
#pragma pack(pop)

/* Both malloc their result; null without memory. */
struct packet_list *midi_bytes_of(const struct event_list *events);
struct event_list *midi_events_of(const struct packet_list *packets, int protocol);
#endif
