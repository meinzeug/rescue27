"""Check rendered A4 output, independent of Flutter and Dart's QR generator.
Requires Poppler, Pillow and zxing-cpp. Run after lending_labels.dart.
"""
import json
from pathlib import Path
import subprocess
import sys
import zxingcpp
from PIL import Image

directory = Path(sys.argv[1])
sheets = []
for name in ['Etiketten', 'Nachdruck', 'Ersetzt']:
    pdf = directory / (name + '.pdf')
    expected = json.loads(pdf.with_suffix('.json').read_text())
    subprocess.run(['pdftoppm', '-r', '180', '-singlefile', '-png', pdf, pdf.with_suffix('')], check=True)
    with Image.open(pdf.with_suffix('.png')) as page:
        assert abs(page.width / 180 * 25.4 - 210) < .3
        assert abs(page.height / 180 * 25.4 - 297) < .3
        codes = sorted(zxingcpp.read_barcodes(page), key=lambda r: r.position.top_left.x)
        assert [code.text for code in codes] == list(expected), name
        assert len(codes) == 2 and len(set(expected.values())) == 2
        sheets.append(expected)
        page.thumbnail((850, 1200))
        page.save(directory / (name + '-preview.png'))
    print(name, 'A4, 2/2 Geräte korrekt gelesen und zugeordnet.')
assert sheets[0] == sheets[1]
assert list(sheets[2].values()) == list(sheets[0].values())
assert list(sheets[0])[0] not in sheets[2] and list(sheets[0])[1] in sheets[2]
print('Nachdruck stabil, beim Ersetzen nur der erste Code geändert.')
