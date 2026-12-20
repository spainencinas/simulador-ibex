"""Ajusta los archivos Android generados por `flutter create`."""
import re
from pathlib import Path

app = Path(__file__).resolve().parent.parent / "app"

# Quitar el test de ejemplo que genera flutter create
ejemplo = app / "test" / "widget_test.dart"
if ejemplo.exists():
    ejemplo.unlink()

# --- AndroidManifest ---------------------------------------------------------
man = app / "android/app/src/main/AndroidManifest.xml"
s = man.read_text()
permisos = """
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
"""
if "android.permission.INTERNET" not in s:
    s = s.replace("<application", permisos + "    <application", 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="Simulador IBEX"', s, count=1)
navegador = """        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
"""
if "<queries>" in s and 'android:scheme="https"' not in s:
    s = s.replace("<queries>\n", "<queries>\n" + navegador, 1)
elif "<queries>" not in s:
    s = s.replace("</manifest>", "    <queries>\n" + navegador + "    </queries>\n</manifest>")
# Proveedor de archivos para abrir el instalador con la actualización descargada
proveedor = """        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.archivos"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/rutas_archivos"/>
        </provider>
"""
if "FileProvider" not in s:
    s = s.replace("    </application>", proveedor + "    </application>", 1)
    if "FileProvider" not in s:
        raise SystemExit("No se pudo añadir el FileProvider")
man.write_text(s)
xml = app / "android/app/src/main/res/xml"
xml.mkdir(parents=True, exist_ok=True)
(xml / "rutas_archivos.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<paths>\n    <cache-path name="cache" path="."/>\n</paths>\n')

# Versión de la app (sale del pubspec) para comprobar actualizaciones
import re as _re
_v = _re.search(r"^version:\s*([0-9.]+)\+(\d+)", (app / "pubspec.yaml").read_text(), _re.M)
(app / "lib/version.dart").write_text(
    "/// Generado al compilar a partir de pubspec.yaml.\n"
    f"const versionApp = '{_v.group(1)}';\n"
    f"const compilacionApp = {_v.group(2)};\n")
print("Versión", _v.group(1), "compilación", _v.group(2))

# --- build.gradle --------------------------------------------------------------
groovy = app / "android/app/build.gradle"
kts = app / "android/app/build.gradle.kts"
# Clave de firma fija (la misma en todas las versiones, para poder actualizar
# la app sin desinstalarla)
clave = (Path(__file__).resolve().parent / "debug.keystore").as_posix()

if groovy.exists():
    g = groovy.read_text()
    if "coreLibraryDesugaringEnabled" not in g:
        g = g.replace("compileOptions {", "compileOptions {\n        coreLibraryDesugaringEnabled true", 1)
    if "signingConfigs {" not in g:
        g = g.replace("    buildTypes {", f"""    signingConfigs {{
        estable {{
            storeFile file("{clave}")
            storePassword "android"
            keyAlias "androiddebugkey"
            keyPassword "android"
        }}
    }}

    buildTypes {{""", 1)
    g = g.replace("signingConfig = signingConfigs.debug",
                  "signingConfig = signingConfigs.estable\n            minifyEnabled false\n            shrinkResources false", 1)
    if "signingConfigs.estable" not in g:
        raise SystemExit("No se pudo configurar la firma")
    if "desugar_jdk_libs" not in g:
        g += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:1.2.2'\n}\n"
    if "androidx.core:core" not in g:
        g += "\ndependencies {\n    implementation 'androidx.core:core:1.12.0'\n}\n"
    groovy.write_text(g)
    print(g)
elif kts.exists():
    g = kts.read_text()
    if "isCoreLibraryDesugaringEnabled" not in g:
        g = g.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
    if "signingConfigs {" not in g:
        g = g.replace("    buildTypes {", f"""    signingConfigs {{
        create("estable") {{
            storeFile = file("{clave}")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }}
    }}

    buildTypes {{""", 1)
    g = g.replace("signingConfig = signingConfigs.getByName(\"debug\")",
                  "signingConfig = signingConfigs.getByName(\"estable\")\n            isMinifyEnabled = false\n            isShrinkResources = false", 1)
    if "desugar_jdk_libs" not in g:
        g += "\ndependencies {\n    coreLibraryDesugaring(\"com.android.tools:desugar_jdk_libs:2.1.4\")\n}\n"
    if "androidx.core:core" not in g:
        g += "\ndependencies {\n    implementation(\"androidx.core:core:1.12.0\")\n}\n"
    kts.write_text(g)
    print(g)
print(s)

# --- Icono de la app -----------------------------------------------------------
import shutil
iconos = Path(__file__).resolve().parent / "icono"
res = app / "android/app/src/main/res"
for carpeta in iconos.iterdir():
    destino = res / carpeta.name
    destino.mkdir(parents=True, exist_ok=True)
    shutil.copy(carpeta / "ic_launcher.png", destino / "ic_launcher.png")
print("Icono copiado")

# --- MainActivity con el canal de batería ---------------------------------------
actividades = list((app / "android/app/src/main").rglob("MainActivity.kt"))
nuestra = (Path(__file__).resolve().parent / "MainActivity.kt").read_text()
if actividades:
    original = actividades[0].read_text()
    paquete = original.splitlines()[0]
    actividades[0].write_text(paquete + "\n" + "\n".join(nuestra.splitlines()[1:]) + "\n")
    print("MainActivity sustituida en", actividades[0])
else:
    raise SystemExit("No se encontró MainActivity.kt")
