#!/usr/bin/env python3
"""Makes a Tabi passport check-in code for a partner spot.

    python3 tool/make_checkin_code.py varanasi-assi-ghat

Prints the code to put in the spot's QR code or NFC tag (keep it private:
anyone with it can check in, if they are also at the spot) and the hash to
put in assets/data/passport_spots.json as that spot's "checkInKeySha256".
"""
import hashlib
import secrets
import sys

if len(sys.argv) != 2:
    sys.exit(__doc__)
spot_id = sys.argv[1]
key = secrets.token_urlsafe(18)
print("code (QR / NFC):  tabi://checkin/%s?k=%s" % (spot_id, key))
print("checkInKeySha256: %s" % hashlib.sha256(("%s:%s" % (spot_id, key)).encode()).hexdigest())
