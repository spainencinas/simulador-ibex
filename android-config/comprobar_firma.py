"""Comprueba que el APK está firmado con la clave fija del repositorio."""
import re
import subprocess
import sys
from pathlib import Path

apk = sys.argv[1]
clave = Path(__file__).resolve().parent / "debug.keystore"


def sha256(salida: str) -> str:
    m = re.search(r"SHA256:\s*([0-9A-F:]+)", salida)
    if not m:
        raise SystemExit("No se pudo leer la huella:\n" + salida)
    return m.group(1)


de_apk = sha256(subprocess.run(["keytool", "-printcert", "-jarfile", apk],
                               capture_output=True, text=True).stdout)
de_clave = sha256(subprocess.run(["keytool", "-list", "-v", "-keystore", str(clave),
                                  "-storepass", "android"],
                                 capture_output=True, text=True).stdout)
print("Firma del APK:  ", de_apk)
print("Clave del repo: ", de_clave)
if de_apk != de_clave:
    raise SystemExit("ERROR: el APK no está firmado con la clave fija")
print("Firma correcta")
