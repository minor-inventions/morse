"""Sign and verify a local package using disposable test keys and no GitHub access."""
from pathlib import Path
import subprocess
import shutil
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import omarchy_release as publisher

beta = sys.argv[1]
commit = publisher.git("rev-parse", "HEAD")
with tempfile.TemporaryDirectory() as tmp:
    gpg = ["gpg", "--homedir", tmp, "--batch"]
    subprocess.run([*gpg, "--passphrase", "", "--quick-generate-key", "Morse test <test@example.invalid>",
                    "ed25519", "sign", "1d"], check=True, stderr=subprocess.DEVNULL)
    keys = subprocess.check_output([*gpg, "--with-colons", "--list-keys"], stderr=subprocess.DEVNULL)
    fingerprint = next(k.split(b":")[9].decode() for k in keys.splitlines() if k.startswith(b"fpr:"))
    folder = Path(tmp) / "packages"
    folder.mkdir()
    for name in publisher.filenames(beta):
        shutil.copyfile(Path("Omarchy/.build/packages") / name, folder / name)
    public = subprocess.check_output([*gpg, "--export"])
    meta = publisher.signatures(folder, beta, commit, True, subprocess.check_output([*gpg, "--export-secret-keys"]), fingerprint)
    verified = publisher.signatures(folder, beta, commit, False, public, fingerprint)
    assert meta == verified
    db = subprocess.check_output(["bsdtar", "-xOf", folder / "morse.db"]).decode()
    pkg = publisher.filenames(beta)[0]
    assert pkg in db and meta["sha256"][pkg] in db
    print(f"Verified {pkg}, signed repository and source manifest")
    (folder / pkg).write_bytes(b"incomplete")
    try:
        publisher.signatures(folder, beta, commit, False, public, fingerprint)
    except subprocess.CalledProcessError:
        print("Rejected damaged package")
    else:
        raise AssertionError("Damaged package passed verification")
