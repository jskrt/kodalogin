#!/usr/bin/python3
"""koda-depth: cut the land (mountains, trees, buildings, people: everything that isn't sky) out of
a wallpaper, so the Koda login and lock screens can draw it in front of the clock, like an
iPhone's depth effect, and pick a clock colour that reads on the sky.

    koda-depth.py WALLPAPER OUT.png    # writes OUT.png (the land, sky transparent) if it has a skyline
    koda-depth.py --lock               # for the lock screen's wallpaper (~/.config/kscreenlockerrc)
    koda-depth.py --get-model          # download the sky model (176 MB) to ~/.local/share/koda/models

Prints:
    skyline=<fraction>|none   how far down the highest land behind the clock is (none: no depth)
    ink=light|dark            the clock's colour: light on darker skies, dark on bright ones
    method=model|simple|none  how the sky was found

With onnxruntime and numpy (python3-onnxruntime, python3-numpy) and the model, a neural network
finds the sky (SkySeg, MIT; via huggingface.co/JianyuanWang/skyseg), and its edge is snapped to
the picture's with a guided filter. Otherwise a simple finder looks for a skyline (the first sharp
drop in brightness with land below, column by column) and gives up when it isn't clear.
"""
import configparser, glob, hashlib, os, subprocess, sys, tempfile, urllib.parse
from PIL import Image, ImageFilter, ImageStat

MODEL_URL = "https://huggingface.co/JianyuanWang/skyseg/resolve/main/skyseg.onnx"
MODEL_SHA256 = "ab9c34c64c3d821220a2886a4a06da4642ffa14d5b30e8d5339056a089aa1d39"
OUT_MAX = 3840      # the cutout is drawn over the same picture, scaled the same way: screen-sized is plenty
WORK = 1440         # the width we work at
BRIGHT_SKY = 225    # sky brighter than this (0–255) behind the clock gets the dark clock


def data_home(home=None):
    home = home or os.path.expanduser("~")
    return os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share")


def model_path():
    places = [os.environ.get("KODA_MODEL", ""), os.path.join(data_home(), "koda", "models", "skyseg.onnx")]
    # (run with sudo by the login installer: the person's own copy)
    if os.environ.get("SUDO_USER"):
        places.append(os.path.join(os.path.expanduser("~" + os.environ["SUDO_USER"]), ".local", "share", "koda", "models", "skyseg.onnx"))
    places.append("/usr/share/koda/models/skyseg.onnx")
    return next((p for p in places if p and os.path.isfile(p)), None)


def get_model():
    import urllib.request
    d = os.path.join(data_home(), "koda", "models"); os.makedirs(d, exist_ok=True)
    dest = os.path.join(d, "skyseg.onnx"); part = dest + ".part"
    print("downloading the sky model (176 MB)…")
    urllib.request.urlretrieve(MODEL_URL, part)
    h = hashlib.sha256()
    with open(part, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    if h.hexdigest() != MODEL_SHA256:
        os.remove(part); sys.exit("the download didn't match the model's checksum; not using it")
    os.rename(part, dest); print(dest)


def load(path):
    """The picture as RGB; .jxl (Fedora's own wallpapers) through ImageMagick if Pillow can't."""
    try:
        return Image.open(path).convert("RGB")
    except Exception:
        with tempfile.NamedTemporaryFile(suffix=".png") as t:
            subprocess.run(["magick", path + "[0]", t.name], check=True, capture_output=True)
            return Image.open(t.name).convert("RGB")


# ---- the sky, by the model ----

def sky_model(img):
    """Sky probability (an L image, 255 = sky) at img's size, or None without the model."""
    try:
        import numpy as np, onnxruntime as ort
    except ImportError:
        return None
    path = model_path()
    if not path:
        return None
    sess = ort.InferenceSession(path, providers=["CPUExecutionProvider"])
    inp = sess.get_inputs()[0]
    size = inp.shape[2] if isinstance(inp.shape[2], int) else 320
    x = np.asarray(img.resize((size, size), Image.BILINEAR), dtype=np.float32) / 255.0
    x = (x - [0.485, 0.456, 0.406]) / [0.229, 0.224, 0.225]
    x = x.transpose(2, 0, 1)[None].astype(np.float32)
    out = np.array(sess.run(None, {inp.name: x})[0]).squeeze()
    lo, hi = float(out.min()), float(out.max())
    if hi - lo < 1e-6:
        return Image.new("L", img.size, 0)
    p = (out - lo) / (hi - lo)
    sky = Image.fromarray((p * 255).astype(np.uint8)).resize(img.size, Image.BILINEAR)
    # snap the (coarse, 320 px) edge to the picture's own edges
    guide = np.asarray(img.convert("L"), dtype=np.float32) / 255.0
    s = guided(guide, np.asarray(sky, dtype=np.float32) / 255.0, r=max(4, img.width // 120), eps=1e-3)
    s = np.clip((s - 0.5) * 3 + 0.5, 0, 1)    # a crisp, still soft, edge
    return Image.fromarray((s * 255).astype(np.uint8))


def guided(I, p, r, eps):
    import numpy as np
    def box(a):
        c = np.cumsum(np.cumsum(np.pad(a, ((r + 1, r), (r + 1, r)), mode="edge"), 0), 1)
        return c[2 * r + 1:, 2 * r + 1:] - c[:-2 * r - 1, 2 * r + 1:] - c[2 * r + 1:, :-2 * r - 1] + c[:-2 * r - 1, :-2 * r - 1]
    n = box(np.ones_like(I))
    mI, mp = box(I) / n, box(p) / n
    a = (box(I * p) / n - mI * mp) / (box(I * I) / n - mI * mI + eps)
    b = mp - a * mI
    return box(a) / n * I + box(b) / n


# ---- the sky, simply (no model) ----

def sky_simple(img, W=960):
    """Sky (an L image, 255 = sky) at img's size from a column-by-column skyline, or None when
    there isn't a clear one."""
    w, h = img.size
    H = round(h * W / w)
    small = img.resize((W, H), Image.LANCZOS).filter(ImageFilter.GaussianBlur(2))
    px = small.load()
    L = [[0.299 * px[x, y][0] + 0.587 * px[x, y][1] + 0.114 * px[x, y][2] for y in range(H)] for x in range(W)]
    # The skyline, in each column: the first sharp drop in brightness (at least half as sharp as the
    # sharpest in that column) with land below it, clearly darker than the sky above for a good
    # stretch, so a dark cloud isn't taken for a mountain and a misty crest stays sky.
    run, g = max(6, H // 8), max(2, H // 200)
    line = []
    for x in range(W):
        col = L[x]
        lo, hi = H // 12, H - run
        drop = [0.0] * H
        for y in range(max(lo, g), min(hi, H - g)):
            drop[y] = col[y - g] - col[y + g]
        m = max(drop)
        y0 = H
        if m > 8:
            for y in range(lo, hi):
                if drop[y] >= 0.5 * m:
                    above = max(col[max(0, y - H // 20):max(1, y - g)])
                    if sum(col[y + g:y + g + run]) / run < 0.85 * above:
                        while y + 1 < hi and drop[y + 1] > drop[y]:
                            y += 1
                        y0 = y
                        break
        line.append(y0)
    k = 6
    med = [sorted(line[max(0, i - k):i + k + 1])[len(line[max(0, i - k):i + k + 1]) // 2] for i in range(W)]
    # Not a clear skyline: it jumps about (a pattern, not a horizon), or there's land at the top
    # or none at all across much of the picture
    jumps = sum(abs(med[i + 1] - med[i]) > H * 0.03 for i in range(W - 1)) / (W - 1)
    if jumps > 0.02 or sum(v < H * 0.1 for v in med) > W * 0.3 or sum(v >= H - run for v in med) > W * 0.3:
        return None
    a = 3
    avg = [sum(med[max(0, i - a):i + a + 1]) / len(med[max(0, i - a):i + a + 1]) for i in range(W)]
    sky = Image.new("L", (W, 2000), 0)
    sp = sky.load()
    for x, f in enumerate(avg):
        for y in range(0, min(2000, int(f / H * 2000))):
            sp[x, y] = 255
    return sky.resize((w, h), Image.BICUBIC).filter(ImageFilter.GaussianBlur(1.5))


# ---- what the screens need ----

def analyse(img):
    """{'land': L image (255 = land) or None, 'skyline': fraction or None, 'ink', 'method'}"""
    work = img.resize((WORK, round(img.height * WORK / img.width)), Image.LANCZOS) if img.width > WORK else img
    w, h = work.size
    method, sky = "model", sky_model(work)
    if sky is None:
        method, sky = "simple", sky_simple(work)
    skyline = None
    if sky is not None:
        sp = sky.load()
        # sky enough, and mostly at the top, or no depth
        frac = sum(sky.resize((96, 64)).histogram()[128:]) / (96 * 64)
        # the highest land behind the clock (the middle 40%): the first land in each column, with
        # stray specks ignored, then the higher end of those
        tops = []
        for x in range(int(w * 0.3), int(w * 0.7), max(1, w // 400)):
            y = 0
            while y < h and sp[x, y] > 127:
                y += 1
            tops.append(y)
        tops.sort()
        if 0.04 < frac < 0.9 and tops:
            skyline = tops[len(tops) // 10] / h
        if os.environ.get("KODA_DEBUG"):
            print("sky=%.2f highest-land=%s" % (frac, tops[len(tops) // 10] / h if tops else None))
        # no room for a clock above it, or no land behind it at all
        if skyline is not None and not (0.3 <= skyline <= 0.95):
            skyline = None
    # the clock's colour, from the sky behind where it rests
    top = int(h * 0.08); bottom = int(h * (skyline if skyline else 0.55))
    region = work.crop((int(w * 0.2), top, int(w * 0.8), max(top + 1, bottom))).convert("L")
    if sky is not None and skyline:
        m = sky.crop((int(w * 0.2), top, int(w * 0.8), max(top + 1, bottom))).point(lambda v: 255 if v > 127 else 0)
        bright = ImageStat.Stat(region, m).mean[0] if m.getbbox() else ImageStat.Stat(region).mean[0]
    else:
        bright = ImageStat.Stat(region).mean[0]
    ink = "dark" if bright > BRIGHT_SKY else "light"
    if os.environ.get("KODA_DEBUG"):
        print("brightness=%.0f" % bright)
    if skyline is None:
        return {"land": None, "skyline": None, "ink": ink, "method": "none" if sky is None else method}
    land = sky.point(lambda v: 255 - v)
    return {"land": land, "skyline": skyline, "ink": ink, "method": method}


def make(src, out):
    img = load(src)
    r = analyse(img)
    if r["land"] is not None:
        if img.width > OUT_MAX:
            img = img.resize((OUT_MAX, round(img.height * OUT_MAX / img.width)), Image.LANCZOS)
        cut = img.copy()
        cut.putalpha(r["land"].resize(img.size, Image.BICUBIC))
        cut.save(out, optimize=True)
    return r


def report(r):
    print("skyline=" + ("%.3f" % r["skyline"] if r["skyline"] is not None else "none"))
    print("ink=" + r["ink"]); print("method=" + r["method"])


def lock_wallpaper():
    """The lock screen's wallpaper URL, exactly as the lock screen sees it."""
    rc = configparser.ConfigParser(interpolation=None, strict=False)
    rc.optionxform = str
    rc.read(os.path.expanduser("~/.config/kscreenlockerrc"))
    return rc.get("Greeter][Wallpaper][org.kde.image][General", "Image", fallback="")


def main():
    if sys.argv[1:] == ["--get-model"]:
        return get_model()
    if sys.argv[1:] == ["--lock"]:
        # ~/.local/share/koda/depth/<md5 of the wallpaper URL>@<skyline|none>@<ink>.png
        url = lock_wallpaper()
        d = os.path.join(data_home(), "koda", "depth"); os.makedirs(d, exist_ok=True)
        for old in glob.glob(os.path.join(d, "*.png")):
            os.remove(old)
        path = urllib.parse.unquote(urllib.parse.urlparse(url).path) if url.startswith("file:") else url
        if not url or not os.path.isfile(path):
            print("no lock screen wallpaper picture"); return
        tmp = os.path.join(d, ".new.png")
        r = make(path, tmp)
        if r["land"] is None:
            Image.new("RGBA", (1, 1), (0, 0, 0, 0)).save(tmp)   # (nothing in front; still says the ink)
        sk = "%.3f" % r["skyline"] if r["skyline"] is not None else "none"
        os.rename(tmp, os.path.join(d, "%s@%s@%s.png" % (hashlib.md5(url.encode()).hexdigest(), sk, r["ink"])))
        return report(r)
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, out = sys.argv[1], sys.argv[2]
    if os.path.exists(out):
        os.remove(out)
    report(make(src, out))


main()
