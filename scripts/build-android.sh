#!/bin/sh
# Dựng APK thử nghiệm bằng SDK/NDK có sẵn, không cần Gradle. Kết quả: build/android/pinviet.apk
set -eu
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?cần đặt ANDROID_HOME}"
last() { ls -d "$1"/* | sort -V | tail -1; }
BT=$(last "$ANDROID_HOME/build-tools"); NDK=$(last "$ANDROID_HOME/ndk")
JAR=$ANDROID_HOME/platforms/android-36/android.jar
BIN=$(last "$NDK/toolchains/llvm/prebuilt")/bin
OUT=build/android; rm -rf "$OUT"; mkdir -p "$OUT/classes" "$OUT/apk/assets"

for pair in aarch64-linux-android:arm64-v8a:aarch64-linux-android armv7-linux-androideabi:armeabi-v7a:armv7a-linux-androideabi x86_64-linux-android:x86_64:x86_64-linux-android; do
  IFS=: read -r rust abi clang <<P
$pair
P
  # PINVIET_ABIS="arm64-v8a" để chỉ dựng một loại máy khi đang phát triển.
  case " ${PINVIET_ABIS:-$abi} " in *" $abi "*) ;; *) continue ;; esac
  # Chỉ dựng thư viện tĩnh nên Rust không cần trình liên kết của NDK.
  cargo rustc -q --release -p pinviet-ffi --features speech --target "$rust" --crate-type staticlib
  mkdir -p "$OUT/apk/lib/$abi"
  "$BIN/${clang}26-clang" -shared -O2 -Icrates/ffi/include apps/android/jni/pinviet_jni.c \
    "target/$rust/release/libpinviet.a" -Wl,-z,max-page-size=16384 -Wl,--gc-sections -Wl,-s -Wl,--no-undefined -lm -ldl \
    -o "$OUT/apk/lib/$abi/libpinviet_jni.so"
done
scripts/get-speech.sh
cp data/speech/vi.tzf data/speech/zh.tzf data/speech/vad.onnx data/giay-phep-nghe.txt data/LICENSE-tinyasr.txt data/ghi-cong.txt assets/tieng/*.wav "$OUT/apk/assets/"
if [ -f data/dict.bin ]; then cp data/dict.bin data/NOTICE.md "$OUT/apk/assets/"; fi

"$BT/aapt2" compile --dir apps/android/res -o "$OUT/res.zip"
"$BT/aapt2" link -I "$JAR" --manifest apps/android/AndroidManifest.xml --replace-version \
  --version-name "${PINVIET_VERSION:-0.1.0}" --version-code "${PINVIET_BUILD:-1}" -A "$OUT/apk/assets" -0 wav -0 tzf -0 onnx -0 bin --java "$OUT/gen" -o "$OUT/raw.apk" "$OUT/res.zip"
javac -nowarn --release 11 -cp "$JAR" -d "$OUT/classes" apps/android/java/org/pinviet/ime/*.java "$OUT/gen/org/pinviet/ime/R.java"
"$BT/d8" --release --min-api 26 --lib "$JAR" --output "$OUT/apk" $(find "$OUT/classes" -name '*.class')
(cd "$OUT/apk" && zip -q -r ../raw.apk classes.dex lib)
"$BT/zipalign" -f -P 16 4 "$OUT/raw.apk" "$OUT/aligned.apk"
# Không có khoá phát hành thì dùng khoá thử nghiệm tạo tại chỗ, không đưa vào git.
KEY=${PINVIET_KEYSTORE:-build/debug.keystore}; export PINVIET_KEYPASS="${PINVIET_KEYPASS:-android}"
[ -f "$KEY" ] || keytool -genkeypair -keystore "$KEY" -storepass android -keypass android -alias debug \
  -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=PinViet Debug" >/dev/null 2>&1
"$BT/apksigner" sign --ks "$KEY" --ks-pass env:PINVIET_KEYPASS --out "$OUT/pinviet.apk" "$OUT/aligned.apk"
echo "Đã dựng $OUT/pinviet.apk"
