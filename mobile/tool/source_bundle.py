"""Create a clean private delivery of both projects. No local build state."""
from pathlib import Path
import re
import subprocess
import zipfile

root = Path(__file__).resolve().parents[2]
files = set(filter(None,subprocess.check_output(
    ['git','ls-files','--cached','--others','--exclude-standard','-z'],
    cwd=root).decode('utf8').split(chr(0))))
files.update(['mobile/android/gradlew','mobile/android/gradlew.bat',
              'mobile/android/gradle/wrapper/gradle-wrapper.jar'])
forbidden = re.compile(r'(^|/)(node_modules|\.firebase[^/]*|\.env[^/]*|\.gradle|\.dart_tool|__pycache__|\.git|build|dist|\.emulator-cache)(/|$)|\.(pem|jks|keystore|apk|aab|p12|p8|log|pyc|sqlite(?:-wal|-shm)?|db)$|/(google-services\.json|GoogleService-Info.plist|main_live.dart|firebase_options.dart|key.properties|local.properties)$',re.I)
dest = root/'dist'/'RESCUE27-2.7.0-Quellcode.zip'
dest.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(dest,'w',zipfile.ZIP_DEFLATED,compresslevel=7) as bundle:
    for name in sorted(files):
        path = root/name
        if forbidden.search(name) or not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(root):
            raise RuntimeError('Unzulässige Datei im Paket: '+name)
        if path.suffix in {'.json','.dart','.js','.kt','.swift','.ts','.yaml','.xml','.plist','.md','.sh','.properties','.kts'}:
            body=path.read_text()
            if re.search(r'-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----|AIza[0-9A-Za-z_-]{35}|ghp_[A-Za-z0-9]{32,}',body):
                raise RuntimeError('Schlüsselverdacht in '+name)
        bundle.write(path,'rescue27/'+name)
with zipfile.ZipFile(dest) as bundle:
    assert not bundle.testzip()
    for name in ('README.md','mobile/lib/main.dart','mobile/lib/mesh/network.dart','mobile/lib/team/desk.dart','mobile/pubspec.lock','mobile/android/gradle/wrapper/gradle-wrapper.jar','backend/firebase.json','backend/functions/index.js','backend/test/team.test.js','backend/firestore.rules','mobile/lib/calls/service.dart','mobile/assets/pantry/index.html','mobile/assets/pantry/bbk-data.js','mobile/assets/pantry/bbk.js','mobile/assets/handbook/haus.json','mobile/assets/fieldart/tafel6.webp','backend/standalone/calls.js','backend/standalone/server.js','backend/standalone/google.js','backend/standalone/download.js','backend/dashboard/access.js','mobile/assets/google-signin.png','backend/dashboard/index.html','backend/standalone/energy.js','backend/standalone/energy-gas.js','backend/standalone/energy-sources.js','backend/dashboard/energy.js','backend/dashboard/bbk.js','mobile/lib/energy/feed.dart','backend/standalone/family.js','backend/standalone/products.js','mobile/lib/family/controller.dart','mobile/lib/preparedness/barcode.dart'):
        assert 'rescue27/'+name in bundle.namelist()
    for name in ('backend/dashboard/navigation.css', 'backend/dashboard/stock-links.css',
                 'mobile/assets/pantry/routes.js', 'mobile/lib/lending/contact.dart',
                 'mobile/lib/quick_access.dart', 'mobile/lib/quick_catalog.dart',
                 'mobile/test/quick_access_test.dart', 'mobile/test/pantry_jump_test.dart',
                 'mobile/assets/handbook/vorsorge.json', 'mobile/assets/handbook/touren.json',
                 'mobile/assets/handbook/kueche.json', 'mobile/tool/handbook_meals.py',
                 'mobile/tool/handbook_house.py', 'mobile/tool/handbook_tours.py',
                 'tests/pantry_navigation.cjs', 'tests/dashboard_navigation.cjs'):
        assert 'rescue27/'+name in bundle.namelist()
    print(len(bundle.namelist()),'Dateien,',dest.stat().st_size,'Bytes, Integrität geprüft')
