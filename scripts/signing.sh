# Honva Developer ID。固定证书指纹，避免同名证书或临时签名替换已有身份。
readonly YUGE_SIGNING_IDENTITY=8A24FBA7A1714D1EE152AB5D317A8857D7376B6C

require_yuge_identity() {
    if ! security find-identity -v -p codesigning | grep -F "$YUGE_SIGNING_IDENTITY" >/dev/null; then
        echo "未找到有效的 Honva Developer ID 签名身份（$YUGE_SIGNING_IDENTITY），停止签名。" >&2
        return 1
    fi
}

verify_yuge_signature() {
    codesign --verify --deep --strict --all-architectures \
        -R="identifier \"com.cleaner.app\" and certificate leaf = H\"$YUGE_SIGNING_IDENTITY\"" "$1"
}
