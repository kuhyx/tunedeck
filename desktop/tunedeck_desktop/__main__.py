"""`python -m tunedeck_desktop` (this module only ever runs as __main__)."""

import sys

from tunedeck_desktop.cli import main

raise SystemExit(main(sys.argv[1:]))
