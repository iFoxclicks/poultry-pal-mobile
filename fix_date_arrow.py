import os, sys
ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
OLD = "    final next = _selectedDate.add(Duration(days: days));\n"
NEW = ("    // move by calendar day (DateTime.now() carries a time-of-day, which made\n"
       "    // \"tomorrow\" look like it was in the future and blocked the > arrow)\n"
       "    final next = DateTime(_selectedDate.year, _selectedDate.month,\n"
       "        _selectedDate.day + days);\n")
for f in ['driver_purchase_screen.dart', 'driver_sale_screen.dart', 'driver_expense_screen.dart']:
    p = os.path.join(ROOT, 'lib', 'screens', 'driver', f)
    raw = open(p, 'rb').read().decode('utf-8')
    crlf = '\r\n' in raw
    t = raw.replace('\r\n', '\n')
    n = t.count(OLD)
    if n != 1:
        print(f'{f}: expected 1 match, found {n} (already fixed?)'); continue
    t = t.replace(OLD, NEW)
    open(p, 'wb').write((t.replace('\n', '\r\n') if crlf else t).encode('utf-8'))
    print(f'{f}: fixed')
