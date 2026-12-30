# Libraries, devices and security

### Open source libraries macOS ships are the host's copy
ICU, expat, ncurses, libedit, CUPS, libxml2, libxslt and SQLite are the same source on both
systems, so imports bind to the host's (`src/frameworks/hostlib`). Where structures differ
there is a wrapper: ncurses' `cchar_t` and mouse masks, and every call that takes a `FILE`.
Names known to differ otherwise are listed in `hostlib.c` and never bound. A host without a
library costs the program that library, not its start.

### What is not here says so as a Mac does
Bluetooth, cameras, game controllers, smart cards, passkeys and Vision's models have their
real classes and give macOS's own answer for a Mac without them. None pretends to have
looked: a barcode request fails, it does not find nothing. What is only data, such as haptic
patterns and MIDI event lists, works in full. Disks, accounts and Kerberos are the host's.

### Certificates are judged by the host's OpenSSL
It uses the machine's roots or the program's own. Without OpenSSL 3 the answer is "not
trusted". The override that accepts everything is opt-in and logs a warning.

Revocation (OCSP, then CRL) is looked up only when the program adds a revocation policy or
hands over an OCSP response, and only for a chain that is good otherwise. So with the SSL
policy alone a revoked certificate is accepted, and so is one whose other fault, such as its
date, the program makes an exception for.

### The keychain's key is the Secret Service's, or there is none
The login keychain is one file sealed with AES-256-GCM. The desktop's Secret Service keeps
its key and locks with the user's login. libdbus is optional.

- **Without a Secret Service the file is in the clear**, and says so. A key file beside it
  would hide nothing, programs expect no password of ours, and refusing to save would sign
  people out at every start.
- **Once sealed, never in the clear again.** Without the service, calls fail.
- What is in the clear can be read while the keyring is locked; saving asks the user.
- A new key is made only for a new file. One that cannot be opened is left alone.
- The sealed file has a name of its own, so an older bitten does not overwrite it. What that
  one saves is taken in later.
- The key crosses the user's own bus unencrypted: who can listen there can also ask for it.

### Keychain access lists do not stop a hostile program
A program that is not on an item's list has to ask the user before it reads a password, uses
or exports a private key, or changes the list. That binds only programs that go by the calls:
Security runs inside each program here, where a Mac has a process for it. A hostile program
of the same user can read a file in the clear, or ask an unlocked service for the key.

- An item without a list is any program's; a Mac would trust only its maker. Any program may
  delete an item or replace its contents.
- A program is known by its executable's digest, so an updated one has to ask again.
