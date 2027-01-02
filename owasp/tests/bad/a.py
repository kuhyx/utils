os.chmod(path, 0o666)


def unchecked(url):
    with urllib.request.urlopen(url) as reply:
        zipfile.ZipFile(io.BytesIO(reply.read())).extractall("x")
