# City outlines

`Resources/city-outlines.json` is made by these scripts from Overture Maps, release 2026-12-16.0, theme divisions
(© OpenStreetMap contributors under ODbL 1.0; Esri Community Maps and geoBoundaries under CC BY 4.0).
The file is a derived database and stays under ODbL 1.0: https://opendatacommons.org/licenses/odbl/1-0/
Changes made to the data: pieces joined or left out by hand, clipped to the coast, simplified, holes closed.

Paths are the ones they ran with: division_area files in /tmp/ov, the division points in /tmp/ovd/d.parquet.
Order: pick.py, areas.py, byname.py, final.py (the choices by hand), sheet.py (a sheet to look at), write.py.

Left out on purpose, so the plain street map shows: shapes that are mostly desert, sea or countryside (Cairo, Helsinki, Hanoi),
and districts far bigger than the city (Lucknow, Jaipur, Pune).
