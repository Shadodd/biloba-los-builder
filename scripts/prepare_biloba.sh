#!/usr/bin/env bash
set -euo pipefail

cd /mnt/lineage

# 1. Отсутствующий vendor_logtag.mk
sed -i 's/.*vendor_logtag\.mk.*/# &/' device/xiaomi/biloba/device.mk 2>/dev/null || true

# 2. Вырезаем только MiuiSystemUI
find device/xiaomi/biloba vendor/xiaomi/biloba -type f \( -name "*.mk" -o -name "*.bp" \) \
  -exec sed -i -E '/\bMiuiSystemUI\b/d' {} +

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

# 3. configs/sensors/hals.conf
HALS_SRC="$(find device/xiaomi/biloba vendor/xiaomi/biloba -name 'hals.conf' 2>/dev/null | head -n 1 || true)"
if [ -n "$HALS_SRC" ] && [ "$HALS_SRC" != "device/xiaomi/biloba/configs/sensors/hals.conf" ]; then
  mkdir -p device/xiaomi/biloba/configs/sensors
  cp -f "$HALS_SRC" device/xiaomi/biloba/configs/sensors/hals.conf
elif [ ! -f device/xiaomi/biloba/configs/sensors/hals.conf ]; then
  find device/xiaomi/biloba vendor/xiaomi/biloba -type f \( -name "*.mk" -o -name "*.bp" \) \
    -exec sed -i -E '/configs\/sensors\/hals\.conf/d' {} +
fi

# 4. vulkan.mt6768.so -> драйвер Mali
for lib in lib lib64; do
  HW="vendor/xiaomi/biloba/proprietary/vendor/$lib/hw"
  MALI="$HW/../egl/libGLES_mali.so"
  mkdir -p "$HW" "$HW/../egl"
  if [ ! -e "$HW/vulkan.mt6768.so" ]; then
    if [ -f "$MALI" ]; then
      ln -sfn ../egl/libGLES_mali.so "$HW/vulkan.mt6768.so"
    else
      echo "WARNING: нет $MALI"
    fi
  fi
done

# 5. Пребилты
mkdir -p device/xiaomi/biloba/prebuilt
for f in dtb.img dtbo.img kernel; do
  if [ -f "$GITHUB_WORKSPACE/prebuilts/$f" ]; then
    cp -f "$GITHUB_WORKSPACE/prebuilts/$f" "device/xiaomi/biloba/prebuilt/$f"
  elif [ ! -f "device/xiaomi/biloba/prebuilt/$f" ]; then
    echo "ERROR: missing prebuilt $f" >&2
    exit 1
  fi
done
ls -lh device/xiaomi/biloba/prebuilt/

# 6. MediaTek jar из стоковой прошивки
MTK=device/xiaomi/biloba/mtk-jars
mkdir -p "$MTK"
: > "$MTK/Android.bp"
for n in common framework ims-base ims-common telecom-common telephony-base telephony-common; do
  cp "$GITHUB_WORKSPACE/mtk-jars/mediatek-$n.jar" "$MTK/"
  cat >> "$MTK/Android.bp" << EOF
dex_import {
    name: "mediatek-$n",
    jars: ["mediatek-$n.jar"],
}

EOF
  printf '\nPRODUCT_PACKAGES += mediatek-%s\n' "$n" >> device/xiaomi/biloba/device.mk
done

# 7. libwifi-hal-mtk из стокового vendor
WL=device/xiaomi/biloba/mtk-libs
mkdir -p "$WL"
cp "$GITHUB_WORKSPACE/mtk-libs/libwifi-hal.so" "$WL/libwifi-hal-mtk.so"
command -v patchelf >/dev/null || sudo apt-get install -y patchelf
patchelf --set-soname libwifi-hal-mtk.so "$WL/libwifi-hal-mtk.so"
cat > "$WL/Android.bp" << 'EOF'
cc_prebuilt_library_shared {
    name: "libwifi-hal-mtk",
    vendor: true,
    compile_multilib: "64",
    srcs: ["libwifi-hal-mtk.so"],
    check_elf_files: false,
    strip: {
        none: true,
    },
}
EOF

# 8. VNDK 30 из исходников, без MIUI Settings
python3 - << 'EOF'
import re
from pathlib import Path

root = Path("vendor/xiaomi/biloba")
bad = ("com.android.vndk.v30", "priv-app/Settings/Settings.apk")

bp = root / "Android.bp"
text = bp.read_text()
text = re.sub(r'(?ms)^\w+ \{\n.*?^\}\n',
              lambda m: "" if any(b in m.group(0) for b in bad) else m.group(0),
              text)
bp.write_text(text)

for mk in root.glob("*.mk"):
    lines = mk.read_text().splitlines(keepends=True)
    mk.write_text("".join(l for l in lines if not any(b in l for b in bad)))
EOF
printf '\nPRODUCT_EXTRA_VNDK_VERSIONS += 30\n' >> device/xiaomi/biloba/device.mk

# 9. Убираем FM-радио целиком
python3 - << 'EOF'
import re
from pathlib import Path

root = Path("vendor/xiaomi/biloba")
key = re.compile(r'(?m)libfmjni|FMRadio|app/FM/|^LOCAL_MODULE\s*:=\s*FM\s*$')

def drop(path, pattern):
    if not path.exists():
        return
    text = path.read_text()
    new = re.sub(pattern, lambda m: "" if key.search(m.group(0)) else m.group(0), text)
    if new != text:
        path.write_text(new)
        print("FM убран из", path)

drop(root / "Android.bp", r'(?ms)^\w+ \{\n.*?^\}\n')
drop(root / "Android.mk", r'(?ms)^include \$\(CLEAR_VARS\).*?^include \$\(BUILD_\w+\)[^\n]*\n')

for mk in root.glob("*-vendor.mk"):
    lines = mk.read_text().splitlines(keepends=True)
    mk.write_text("".join(l for l in lines if not key.search(l)))
EOF
grep -rnE 'libfmjni|FMRadio|app/FM/' vendor/xiaomi/biloba --include='*.mk' --include='*.bp' || true
# 10. Добиваем остатки MIUI Settings
python3 - << 'EOF'
import re
from pathlib import Path

root = Path("vendor/xiaomi/biloba")
key = "priv-app/Settings/"

mk = root / "Android.mk"
text = mk.read_text()
text = re.sub(r'(?ms)^include \$\(CLEAR_VARS\).*?^include \$\(BUILD_\w+\)[^\n]*\n',
              lambda m: "" if key in m.group(0) else m.group(0), text)
mk.write_text(text)

for f in root.glob("*.mk"):
    lines = f.read_text().splitlines(keepends=True)
    f.write_text("".join(l for l in lines if key not in l))
EOF

if grep -rnE 'libjpgt|liblept|libpngt|libtess|priv-app/Settings/' vendor/xiaomi/biloba --include='*.mk' --include='*.bp'; then
  echo "ERROR: остались ссылки на MIUI Settings"
  exit 1
fi
