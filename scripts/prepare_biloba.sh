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

# 3. Убираем wifi@1.0-service-lazy.biloba и libwifi-hal-mtk из device.mk и wifi/Android.mk
sed -i '/android\.hardware\.wifi@1\.0-service-lazy\.biloba/d' device/xiaomi/biloba/device.mk 2>/dev/null || true
if [ -f device/xiaomi/biloba/wifi/Android.mk ]; then
  sed -i -E 's/^/# /' device/xiaomi/biloba/wifi/Android.mk
  echo "Disabled device/xiaomi/biloba/wifi/Android.mk"
fi

# 4. Фикс отсутствующего configs/sensors/hals.conf
HALS_SRC="$(find device/xiaomi/biloba vendor/xiaomi/biloba -name 'hals.conf' 2>/dev/null | head -n 1 || true)"
if [ -n "$HALS_SRC" ] && [ "$HALS_SRC" != "device/xiaomi/biloba/configs/sensors/hals.conf" ]; then
  mkdir -p device/xiaomi/biloba/configs/sensors
  cp -f "$HALS_SRC" device/xiaomi/biloba/configs/sensors/hals.conf
  echo "Copied hals.conf from $HALS_SRC"
elif [ ! -f device/xiaomi/biloba/configs/sensors/hals.conf ]; then
  find device/xiaomi/biloba vendor/xiaomi/biloba -type f \( -name "*.mk" -o -name "*.bp" \) \
    -exec sed -i -E '/configs\/sensors\/hals\.conf/d' {} +
  echo "Removed missing configs/sensors/hals.conf rules"
fi

# 5. Фикс отсутствующего vulkan.mt6768.so
VULKAN_REL="vendor/xiaomi/biloba/proprietary/vendor/lib/hw/vulkan.mt6768.so"
if [ ! -e "$VULKAN_REL" ]; then
  VULKAN_SRC="$(find device/ vendor/ hardware/ -name 'vulkan.mt6768.so' 2>/dev/null | head -n 1 || true)"
  if [ -n "$VULKAN_SRC" ]; then
    mkdir -p "$(dirname "$VULKAN_REL")"
    cp -f "$VULKAN_SRC" "$VULKAN_REL"
    echo "Copied vulkan.mt6768.so from $VULKAN_SRC"
  fi
fi

# 6. Многострочная зачистка PRODUCT_COPY_FILES для отсутствующих vulkan.mt6768.so и hals.conf
python3 - << 'EOF'
from pathlib import Path
import re

targets = (
    "vendor/xiaomi/biloba/proprietary/vendor/lib/hw/vulkan.mt6768.so",
    "device/xiaomi/biloba/configs/sensors/hals.conf",
)
for root in ("device/xiaomi/biloba", "vendor/xiaomi/biloba"):
    rp = Path(root)
    if not rp.exists():
        continue
    for mk in rp.rglob("*.mk"):
        text = mk.read_text(encoding="utf-8", errors="ignore")
        if not any(t in text for t in targets):
            continue
        new_text = re.sub(
            r'(?m)^[^\n]*(?:vulkan\.mt6768\.so|configs/sensors/hals\.conf)[^\n]*(?:\\\n[^\n]*)*\n?',
            '',
            text,
        )
        if new_text != text:
            mk.write_text(new_text, encoding="utf-8")
            print("Patched:", mk)
EOF

# 7. Пребилты из репозитория (без мусорного файла "a")
mkdir -p device/xiaomi/biloba/prebuilt
if [ -d "$GITHUB_WORKSPACE/prebuilts" ]; then
  for f in dtb.img dtbo.img kernel; do
    [ -f "$GITHUB_WORKSPACE/prebuilts/$f" ] && cp -f "$GITHUB_WORKSPACE/prebuilts/$f" "device/xiaomi/biloba/prebuilt/$f"
  done
fi
ls -lh device/xiaomi/biloba/prebuilt/ || true

# 8. Сброс закэшированных целей упаковки и проблемного HAL
rm -rf \
  out/build-lineage_biloba-package.ninja \
  out/target/product/biloba/obj/SHARED_LIBRARIES/libwifi-hal-mtk_intermediates \
  out/target/product/biloba/obj/EXECUTABLES/android.hardware.wifi@1.0-service-lazy.biloba_intermediates
