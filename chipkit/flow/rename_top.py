# Rename the top cell of a GDS: rename_top.py in.gds out.gds NEW_NAME (needs the klayout Python module)
import sys

import klayout.db as db

ly = db.Layout()
ly.read(sys.argv[1])
t = ly.top_cell()
print("old top", t.name)
t.name = sys.argv[3]
ly.write(sys.argv[2])
print("written", sys.argv[2])
