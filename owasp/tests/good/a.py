os.chmod(path, 0o700)
os.chmod(path, 0o644)


def checked(url, want):
    urllib.request.urlretrieve(url, "a.zip")
    if hashlib.sha256(open("a.zip", "rb").read()).hexdigest() != want:
        raise SystemExit
    with zipfile.ZipFile("a.zip") as packed:
        packed.extractall("x")
