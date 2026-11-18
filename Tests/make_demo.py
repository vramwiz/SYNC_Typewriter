"""本番AUF2が出力したPNG/WAVだけから閲覧用のサンプルを作る。"""

from pathlib import Path
import argparse
import array
import struct
import wave
from PIL import Image, ImageDraw, ImageFont


def checker(size):
    result = Image.new("RGBA", size, "#101010")
    draw = ImageDraw.Draw(result)
    for y in range(0, size[1], 20):
        for x in range(0, size[0], 20):
            if (x // 20 + y // 20) % 2:
                draw.rectangle((x, y, x + 19, y + 19), fill="#1a1a1a")
    return result


def composite(path):
    with Image.open(path) as image:
        return Image.alpha_composite(checker(image.size), image.convert("RGBA")).convert("RGB")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    font = ImageFont.truetype("C:/Windows/Fonts/meiryo.ttc", 18)
    frames = []
    for index in range(100):
        frame = Image.new("RGB", (960, 320), "#183031")
        draw = ImageDraw.Draw(frame)
        draw.text((16, 9), "文字のみ表示 / 簡易", font=font, fill="#f3efdd")
        draw.text((496, 9), "タイプライター全体表示（文字色変更）", font=font, fill="#f3efdd")
        for column, prefix in enumerate(("text", "machine")):
            image = composite(args.source / "Frames" / f"{prefix}_{index:03d}.png")
            frame.paste(image.resize((480, 270), Image.Resampling.LANCZOS), (column * 480, 38))
        draw.rectangle((0, 314, int((index + 1) / 100 * 960), 319), fill="#bfa16c")
        frames.append(frame)
    frames[0].save(args.destination / "typewriter_demo.gif", save_all=True,
                   append_images=frames[1:], duration=50, loop=0, optimize=False)

    frames = []
    for index in range(100):
        frame = Image.new("RGB", (1280, 660), "#183031")
        draw = ImageDraw.Draw(frame)
        labels = ("スムーズ移行", "手前から", "奥から", "移動", "瞬間切替",
                  "フェード", "反動", "紙送り", "中央から開く", "ピント合わせ")
        prefixes = ("text", "zoom", "back", "move", "cut", "fade", "bounce", "paper", "reveal", "focus")
        for cell, prefix in enumerate(prefixes):
            x, y = (cell % 4) * 320, (cell // 4) * 220
            if cell >= 8:
                x = 320 + (cell - 8) * 320
            draw.text((x + 12, y + 5), labels[cell], font=font, fill="#f3efdd")
            image = composite(args.source / "Frames" / f"{prefix}_{index:03d}.png")
            frame.paste(image.resize((320, 180), Image.Resampling.LANCZOS), (x, y + 30))
        draw.rectangle((0, 654, int((index + 1) / 100 * 1280), 659), fill="#bfa16c")
        frames.append(frame)
    frames[0].save(args.destination / "ruby_completion_demo.gif", save_all=True,
                   append_images=frames[1:], duration=50, loop=0, optimize=False)

    contact = Image.new("RGB", (1440, 648), "#183031")
    draw = ImageDraw.Draw(contact)
    labels = ("印字中", "改行・紙送り", "全文完成")
    for row, prefix in enumerate(("text", "machine")):
        for column, index in enumerate((7, 23, 98)):
            x, y = column * 480, row * 324
            label = ("文字のみ" if row == 0 else "全体表示") + " / " + labels[column]
            draw.text((x + 16, y + 9), label, font=font, fill="#f3efdd")
            image = composite(args.source / "Frames" / f"{prefix}_{index:03d}.png")
            contact.paste(image.resize((480, 270), Image.Resampling.LANCZOS), (x, y + 38))
    contact.save(args.destination / "preview.png")

    data = (args.source / "demo_audio.wav").read_bytes()
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError("Unexpected WAV format")
    samples = array.array("h", (max(-32768, min(32767, round(value * 32767)))
                                for (value,) in struct.iter_unpack("<f", data[44:])))
    with wave.open(str(args.destination / "typewriter_audio.wav"), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(48000)
        output.writeframes(samples.tobytes())
    print("Created typewriter_demo.gif, ruby_completion_demo.gif, preview.png, typewriter_audio.wav")


if __name__ == "__main__":
    main()
