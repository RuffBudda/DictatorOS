#!/bin/bash
# Install the canon-ipp CUPS backend and make the Showroom queue survive job errors.
set -e
cd "$(dirname "$0")"
sudo install -m 755 -o root -g root canon-ipp /usr/lib/cups/backend/canon-ipp
sudo lpadmin -p Oryx_Showroom -o printer-error-policy=abort-job
sudo cupsenable Oryx_Showroom
