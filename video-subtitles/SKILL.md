---
name: video-subtitles
description: 为视频转写语音并添加字幕（软字幕/硬字幕），支持跨语言翻译字幕。工具链为 whisper-ctranslate2（本地 ASR）+ ffmpeg。只要用户提到给视频加字幕、配字幕、转写视频/音频、生成 SRT、翻译字幕、烧录字幕，或给出一个视频文件要求"变成有字幕的版本"，就使用本 skill——即使用户没有说出"字幕"二字（例如"把这段视频里说的话写出来"也算）。Use this skill whenever the user wants to subtitle, caption, or transcribe a video/audio file, generate or translate SRT files, or burn subtitles into video.
---

# 视频加字幕

把一个视频文件变成带字幕的版本：本地 ASR 转写 → （可选）翻译 → SRT 质检 → ffmpeg 合成。
全流程离线（首次下载模型除外），不把音视频内容发给任何在线服务。

## 第 0 步：环境检测

先运行环境检测脚本（只读，不做安装）：

```bash
bash scripts/check_env.sh
```

（脚本路径相对于本 skill 目录。）

- 全部 `[OK]` → 直接进入第 1 步。
- 有 `[MISSING]` → 按脚本给出的安装建议协助用户安装，装完复跑脚本确认。
  - `whisper-ctranslate2` 可以直接替用户装（`uv tool install whisper-ctranslate2`），装完用 `--version` 验证。
  - `ffmpeg` 需要 sudo，让用户自己在会话里执行（提示可用 `! sudo apt install ffmpeg` 前缀方式）。
- 注意 `[INFO]` 行：无 GPU 时推荐 `large-v3-turbo`（质量优先）或 `medium`（速度优先）；模型未缓存时提醒用户首次转写会下载约 1.6GB，需要等待。

## 第 1 步：确认三项输入

开工前必须明确三件事，缺一不可。用户没说清的，用 AskUserQuestion 问，不要猜：

1. **视频文件路径**（确认文件存在，且 `ffprobe` 能读出音频流——没有音频流就没有可转写的内容，直接告知用户并停止）。
2. **视频里说的是什么语言**（源语言）。不要依赖 whisper 自动检测——用户指定的语言直接决定转写质量，自动检测在口音、多语混杂时容易翻车。
3. **字幕要什么语言**（目标语言）。与源语言相同 = 纯转写；不同 = 需要翻译。

顺带确认（有默认值，用户没说就用默认）：
- 合成方式：**默认软字幕**（封装进容器，可开关、不重编码、秒级完成）。仅当用户明确要求"烧进画面/硬字幕/所有播放器都能看"时才用硬字幕。
- 模型档位：默认 `large-v3-turbo`；用户赶时间可降到 `medium` 或 `small`。

## 第 2 步：转写生成 SRT

whisper-ctranslate2 直接接受视频文件（内部走 ffmpeg 解音轨），不需要手动抽音频：

```bash
whisper-ctranslate2 "<视频路径>" \
  --model large-v3-turbo \
  --language <源语言代码，如 zh/en/ja> \
  --output_format srt \
  --output_dir <视频所在目录> \
  --vad_filter True
```

- `--vad_filter True` 很重要：用语音活动检测跳过静音段，否则 whisper 在长静音/纯音乐段会幻觉出重复文本。
- 长视频转写耗时较长（CPU 上 large-v3-turbo 大约 1:1~2:1 于视频时长），用 `run_in_background` 跑并告知用户预期时长，期间可先准备后续步骤。
- 翻译分两种情况：
  - 目标语言是**英语**且源语言不是：可加 `--task translate` 让 whisper 直接输出英文 SRT（一步到位，质量可靠）。
  - 目标语言是**其他语言**：先按源语言转写出 SRT，然后**由你自己翻译**——读入 SRT，逐条把文本行翻成目标语言，序号和时间轴一个字符都不动，写出新的 SRT 文件（命名如 `视频名.<目标语言代码>.srt`）。翻译时保持口语字幕风格：短句、不加书面语修饰、专有名词保留原文。

## 第 3 步：SRT 质检

转写完成后打开 SRT 通读一遍，重点检查：

- **幻觉残留**：结尾或静音段出现的重复句、"谢谢观看"类模板句、与内容无关的整句——直接删除该条目并重排序号。
- **单条过长**：一条字幕超过两行或单行超过约 40 个西文字符 / 20 个 CJK 字符时，观众读不完。在语义边界拆行（同一条目内换行）即可，不必重切时间轴。
- **明显错字**：结合上下文修正同音错字、专有名词（能从视频文件名/用户描述推断的优先采信）。

修改后的 SRT 是最终交付物之一，保留在视频旁边，不要删。

## 第 4 步：ffmpeg 合成

**软字幕（默认）**——按容器选字幕编码：

```bash
# mp4 容器
ffmpeg -y -i "<视频>" -i "<字幕.srt>" -c copy -c:s mov_text \
  -metadata:s:s:0 language=<ISO639-2 代码，如 chi/eng/jpn> "<输出_subtitled.mp4>"

# mkv 容器（直接收 srt）
ffmpeg -y -i "<视频>" -i "<字幕.srt>" -c copy -c:s srt \
  -metadata:s:s:0 language=<代码> "<输出_subtitled.mkv>"
```

**硬字幕（仅用户明确要求时）**——需重编码，提前告知耗时与画质代价：

```bash
ffmpeg -y -i "<视频>" -vf "subtitles=<字幕.srt>" -c:a copy "<输出_hardsub.mp4>"
```

- 硬字幕含 CJK 文本时确认系统有 CJK 字体（Ubuntu 通常有 Noto CJK；缺字会渲染成方块）。可用 `force_style` 指定字体：`subtitles=x.srt:force_style='FontName=Noto Sans CJK SC'`。
- `subtitles=` 滤镜路径含空格或特殊字符时需要转义，稳妥做法是先 `cd` 到视频目录用相对文件名。

## 第 5 步：验证与交付

合成不算完成，验证过才算：

```bash
ffprobe -v error -show_entries stream=index,codec_type,codec_name:stream_tags=language -of compact "<输出文件>"
```

- 软字幕：确认输出中存在 `codec_type=subtitle` 的流且 language 标签正确。
- 硬字幕：用 ffmpeg 在有对白的时间点抽一帧（`-ss <时间> -frames:v 1`），用 Read 查看图片确认字幕真的烧进了画面。

最后向用户交付：输出视频路径、SRT 文件路径、转写用的模型与语言参数、质检时做过的修改摘要（删了几条幻觉、改了哪些词）。

## 常见变体

- **只要 SRT 不要合成**：做到第 3 步交付 SRT 即可。
- **双语字幕**：把源语言 SRT 与目标语言 SRT 逐条合并（同一条目内原文一行、译文一行），作为单条字幕流封装；或封装两条独立字幕流（`-map` 两个 srt 输入，各标 language）让播放器切换。问清用户要哪种。
- **已有 SRT 只要合成/翻译**：跳过第 2 步转写，从对应步骤接入。
- **纯音频文件**（mp3/m4a/wav）：同样流程，只是没有第 4 步合成，交付 SRT/TXT。
