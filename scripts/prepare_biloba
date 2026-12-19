#!/usr/bin/env bash
set -euo pipefail

cd /mnt/lineage

# 1. Фикс отсутствующих .mk
sed -i 's/.*vendor_logtag\.mk.*/# &/' device/xiaomi/biloba/device.mk 2>/dev/null || true
sed -i 's/.*SEPolicy\.mk.*/# &/' device/xiaomi/biloba/BoardConfig.mk 2>/dev/null || true

# 2. Вырезаем несуществующие модули mediatek-* и MiuiSystemUI
find device/xiaomi/biloba vendor/xiaomi/biloba -type f \( -name "*.mk" -o -name "*.bp" \) \
  -exec sed -i -E '/mediatek-(common|framework|ims-base|ims-common|telecom-common|telephony-base|telephony-common)|\bMiuiSystemUI\b/d' {} +

python3 - << 'EOF'
from pathlib import Path

p = Path("vendor/xiaomi/biloba/Android.bp")
if p.exists():
    lines = p.read_text(encoding="utf-8").splitlines(keepends=True)
    out, i = [], 0
    while i < len(lines):
        if "{" in lines[i] and not lines[i].lstrip().startswith("//"):
            depth = lines[i].count("{") - lines[i].count("}")
            j, block = i + 1, [lines[i]]
            while j < len(lines) and depth > 0:
                block.append(lines[j])
                depth += lines[j].count("{") - lines[j].count("}")
                j += 1
            if any('"MiuiSystemUI"' in l for l in block):
                i = j
                continue
        out.append(lines[i])
        i += 1
    p.write_text("".join(out), encoding="utf-8")
EOF

# 3. Диагностика и выпиливание libwifi-hal-mtk / wifi@1.0-service-lazy.biloba
echo "=== Searching wifi/mtk references ==="
grep -rnE "wifi@1\.0-service-lazy(\.biloba)?|libwifi-hal-mtk" device/ vendor/ hardware/ 2>/dev/null || true

for root in device/xiaomi/biloba vendor/xiaomi/biloba; do
  [ -d "$root" ] || continue
  while IFS= read -r -d '' f; do
    sed -i -E '/android\.hardware\.wifi@1\.0-service-lazy(\.biloba)?|libwifi-hal-mtk/d' "$f"
  done < <(find "$root" -type f \( -name "*.mk" -o -name "*.bp" -o -name "*.xml" \) -print0)
done

# Если в Android.mk есть блок include $(CLEAR_VARS) ... LOCAL_MODULE := libwifi-hal-mtk
python3 - << 'EOF'
from pathlib import Path
import re

for root in ("device/xiaomi/biloba", "vendor/xiaomi/biloba"):
    rp = Path(root)
    if not rp.exists():
        continue
    for mk in rp.rglob("Android.mk"):
        text = mk.read_text(encoding="utf-8", errors="ignore")
        if "libwifi-hal-mtk" not in text and "wifi@1.0-service-lazy" not in text:
            continue
        blocks = re.split(r'(?=include \$\((?:CLEAR_VARS|BUILD_PREBUILT)\))', text)
        kept = [
            b for b in blocks
            if "libwifi-hal-mtk" not in b and "wifi@1.0-service-lazy.biloba" not in b
        ]
        mk.write_text("".join(kept), encoding="utf-8")
        print("Patched Android.mk:", mk)
EOF

# 4. Пребилты из репозитория (если лежат в prebuilts/)
mkdir -p device/xiaomi/biloba/prebuilt
if [ -d "$GITHUB_WORKSPACE/prebuilts" ]; then
  cp -f "$GITHUB_WORKSPACE/prebuilts/"* device/xiaomi/biloba/prebuilt/ 2>/dev/null || true
fi
ls -lh device/xiaomi/biloba/prebuilt/ || true

# 5. Сброс закэшированных целей упаковки и проблемного HAL
rm -rf \
  out/build-lineage_biloba-package.ninja \
  out/target/product/biloba/obj/SHARED_LIBRARIES/libwifi-hal-mtk_intermediates \
  out/target/product/biloba/obj/EXECUTABLES/android.hardware.wifi@1.0-service-lazy.biloba_intermediates
