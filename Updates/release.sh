#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
notes="${1:?请填写更新说明}"
app="build/余格.app"
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
[[ "$version" =~ ^[0-9]+(\.[0-9]+){2}$ ]] || exit 2
repo=Honva-y/app-updates
tag="yuge-v$version"
url="https://github.com/$repo/releases/download/$tag"
out="build/releases/$version"
mkdir -p "$out"
case "${2:-}" in
    --publish)
        bash Updates/prepare.sh
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        archive="Yuge-$version.zip"
        # 只发布对应标签成功构建的产物，私钥留在本机。
        commit=$(git rev-parse "v$version^{commit}")
        [[ "$commit" == "$(git rev-parse HEAD)" ]] || { echo "请切换到 v$version" >&2; exit 1; }
        run=$(gh run list -R Honva-y/cleaner -w release.yml --commit "$commit" --event push --status success \
            --json databaseId,headBranch --jq ".[] | select(.headBranch == \"v$version\") | .databaseId" | head -1)
        [[ -n "$run" ]] || { echo "找不到 v$version 的成功构建" >&2; exit 1; }
        gh run download "$run" -R Honva-y/cleaner -n 余格 -D "$tmp"
        mv "$tmp/余格-$version.zip" "$tmp/$archive"
        cp "$tmp/余格-$version.dmg" "$out/Yuge-$version.dmg"
        ditto -x -k "$tmp/$archive" "$tmp/unpacked"
        app="$tmp/unpacked/余格.app"
        for key in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString; do
            [[ "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" == "$(plutil -extract "$key" raw Resources/Info.plist)" ]] || exit 1
        done
        cp "$tmp/$archive" "$out/$archive"
        ;;
    --package-only) ;;
    "") ARCHS="arm64 x86_64" bash scripts/build-app.sh ;;
    *) exit 2 ;;
esac
feed="repos/$repo/contents/Yuge/appcast.xml"
python3 Updates/appcast.py "$app" "$out" "$url" "$notes" "${2:-}"
if [[ "${2:-}" != --publish ]]; then
    echo "仅生成本地文件：$out"
    exit 0
fi

# 读取现有清单，拒绝回退版本。写入时带上 SHA，避免覆盖并发发布。
args=()
if gh api "$feed" > "$out/previous.json" 2>"$out/api.log"; then
    sha=$(python3 - "$out/previous.json" "$version" <<'PY'
import base64, json, sys, xml.etree.ElementTree as ET
old = json.load(open(sys.argv[1]))
root = ET.fromstring(base64.b64decode(old["content"]))
if int(root.findtext("./channel/item/{*}version")) >= int(ET.parse(sys.argv[1].replace("previous.json", "appcast.xml")).findtext("./channel/item/{*}version")):
    sys.exit("请递增 CFBundleVersion 后重试")
previous = root.findtext("./channel/item/{*}shortVersionString")
if tuple(map(int, sys.argv[2].split("."))) <= tuple(map(int, previous.split("."))):
    sys.exit("发布版本必须高于 " + previous)
print(old["sha"])
PY
)
    args+=(-f "sha=$sha")
elif ! grep -q 'HTTP 404' "$out/api.log"; then
    cat "$out/api.log" >&2
    exit 1
fi
gh release create "$tag" -R "$repo" --latest=false --title "余格 Yuge $version" --notes "$notes" \
    "$out/Yuge-$version.dmg" "$out/$archive" "$out/appcast.xml"
# 先确认公网可下载且字节一致，再切换客户端使用的更新清单。
for file in "$archive" "Yuge-$version.dmg" appcast.xml; do
    curl -fsSL --retry 3 "$url/$file" -o "$tmp/download"
    cmp "$out/$file" "$tmp/download"
done
gh api --method PUT "$feed" -f message="发布Yuge $version 更新清单" \
    -f content="$(base64 < "$out/appcast.xml" | tr -d '\n')" \
    ${args[@]+"${args[@]}"} --jq .content.html_url
