#!/usr/bin/env bash
# 视频加字幕工具链环境检测。只读检测，不做任何安装。
# 输出每项工具的状态与安装建议，最后以退出码汇总：0=齐备，1=有缺失。

missing=0

check() {
  local name="$1" hint="$2"
  if command -v "$name" >/dev/null 2>&1; then
    local ver
    case "$name" in
      ffmpeg)  ver=$(ffmpeg -version 2>/dev/null | head -1 | awk '{print $3}') ;;
      ffprobe) ver=$(ffprobe -version 2>/dev/null | head -1 | awk '{print $3}') ;;
      whisper-ctranslate2) ver=$(whisper-ctranslate2 --version 2>/dev/null | tail -1 | awk '{print $NF}') ;;
      *) ver="" ;;
    esac
    echo "[OK]      $name ${ver}"
  else
    echo "[MISSING] $name — 安装建议: $hint"
    missing=1
  fi
}

check ffmpeg  "sudo apt install ffmpeg"
check ffprobe "sudo apt install ffmpeg（与 ffmpeg 同包）"
check whisper-ctranslate2 "uv tool install whisper-ctranslate2（无 uv 时: pipx install whisper-ctranslate2）"

# 安装器可用性（仅在需要装 whisper-ctranslate2 时有用）
for inst in uv pipx; do
  if command -v "$inst" >/dev/null 2>&1; then
    echo "[OK]      installer: $inst"
  fi
done

# GPU 探测：决定推荐模型档位
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
  echo "[INFO]    GPU: $(nvidia-smi -L | head -1)"
else
  echo "[INFO]    GPU: 无（CPU int8 推理，推荐模型 large-v3-turbo 或 medium）"
fi

# 已缓存的 whisper 模型（首次转写会自动下载，large-v3-turbo 约 1.6GB）
cache_dir="$HOME/.cache/huggingface/hub"
if [ -d "$cache_dir" ]; then
  models=$(ls "$cache_dir" 2>/dev/null | grep -i whisper | sed 's/^models--//' | tr '\n' ' ')
  [ -n "$models" ] && echo "[INFO]    已缓存模型: $models" || echo "[INFO]    已缓存模型: 无（首次转写将自动下载）"
else
  echo "[INFO]    已缓存模型: 无（首次转写将自动下载）"
fi

exit $missing
