"""Package one Yuge update and sign both the archive and its Sparkle feed."""
from pathlib import Path
import plistlib
import subprocess as sp
import sys
from email.utils import formatdate
from html import escape

app, output, base_url, notes, mode = sys.argv[1:]
info = plistlib.loads((Path(app) / "Contents/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
build = info["CFBundleVersion"]
out = Path(output)
out.mkdir(parents=True, exist_ok=True)
archive = out / f"Yuge-{version}.zip"
feed = out / "appcast.xml"
account = ["--account", "Honva-y.Yuge"]
sign = [".build/sparkle/bin/sign_update", *account]
key = sp.check_output([".build/sparkle/bin/generate_keys", *account, "-p"], text=True).strip()
if key != info["SUPublicEDKey"]:
    sys.exit("钥匙串中的更新密钥与应用公钥不匹配")
sp.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
exe = Path(app) / "Contents/MacOS" / info["CFBundleExecutable"]
archs = sp.check_output(["lipo", "-archs", exe], text=True).split()
if not {"arm64", "x86_64"}.issubset(archs):
    sys.exit("更新包必须支持 arm64 和 x86_64")
if mode != "--publish":
    archive.unlink(missing_ok=True)
    sp.run(["ditto", "-c", "-k", "--keepParent", app, archive], check=True)
signature = sp.check_output([*sign, "-p", archive], text=True).strip()
sp.run([*sign, "--verify", archive, signature], check=True)
feed.write_text(f'''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel>
  <title>Yuge</title>
  <sparkle:bundleIdentifier>{info["CFBundleIdentifier"]}</sparkle:bundleIdentifier>
  <item>
    <title>Yuge {version}</title>
    <pubDate>{formatdate(usegmt=True)}</pubDate>
    <sparkle:version>{build}</sparkle:version>
    <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
    <sparkle:minimumSystemVersion>{info["LSMinimumSystemVersion"]}</sparkle:minimumSystemVersion>
    <description sparkle:format="plain-text">{escape(notes)}</description>
    <enclosure url="{escape(base_url)}/{archive.name}" length="{archive.stat().st_size}"
      type="application/octet-stream" sparkle:edSignature="{signature}"/>
  </item>
</channel>
</rss>
''', encoding="utf-8")
sp.run([*sign, feed], check=True)
sp.run([*sign, "--verify", feed], check=True)
