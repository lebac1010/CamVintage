# Translating RetroReel

RetroReel is a film-camera and photo/video editing app for phones. It looks and speaks like a small darkroom: films, rolls, a light table, developing trays. Voice: warm, plain, brief, never salesy.

## Files
- `build/chu.txt`: the source sentences (Vietnamese), grouped under `# lib/...` headers.
- `tool/dich/en.txt`: the English translation, line for line. Read both side by side; the Vietnamese settles any ambiguity.
- You write `tool/dich/<lang>.txt`: same headers, same order, exactly one line per source line. No blank lines, no numbering, no comments.
- Then run `PYTHONUTF8=1 python tool/l10n.py <lang> tool/dich/<lang>.txt` from the folder `src` until it reports no `LỆCH` (line count) and no `SAI CHỖ TRỐNG` (placeholders). It writes `lib/l10n/<lang>.dart`; never edit that file by hand.
- You also write `tool/dich/may/<lang>.txt`, exactly 10 lines, translating `tool/dich/may/en.txt`.

## Rules
1. A line that is `-` in en.txt stays `-`. The names RetroReel, Instagram, Facebook, ISO, RAW, JPG, HEIC, VHS stay as they are.
2. `{}` is a value. Keep the same number. To change the order write `{1}`, `{2}` for ALL of them in that line.
3. `[one|many]` picks by whether the first value is 1. Use it only if the language has exactly that difference. Where there are more forms (Russian, Arabic) or none, write so the number needs no agreement ("Фото: {}"). No other use of `[`, `]`, `|`.
4. The film names (Vỉa Hè, Hàng Mã, ... in lib/domain/film.dart, each followed by its note) are translated like product names: 1 or 2 short words, at most about 14 characters, ALL DIFFERENT from each other. No film name may equal another film name.
5. Buttons, tabs, tool names and slider names sit in narrow places. Keep them as short as the English, prefer the usual photo-app term of the language, never longer than about 1.4 times the English. The four tab names (Films, Post, Me, and the light table) and editor tabs (Film, Adjust, Crop, Time, Brush, Effects, Frame) must be one short word each.
6. Lines ending with a full stop end with the language's own full stop (。 । ။ and so on; Thai: none). Labels without a full stop get none. The line `Tấm {} trên {}. ` ends with a full stop AND one space, keep both (Thai: just one space).
7. In the long guide texts, button names must match the exact translations you gave those buttons elsewhere.
8. The same Vietnamese term gets the same translation everywhere ("bàn soi" light table, "cuộn" roll, "tráng" develop, "công thức" recipe, "khoanh" mark). Informal but polite address, one form throughout the file.
9. Lowercase source lines (sắc, tắt, yêu thích...) appear inside sentences: write them the way the language writes them mid-sentence.
10. Date line `ngày {} tháng {}`: value 1 is the day, value 2 the month, both numbers; write a short numeric or usual date for the language.
11. Translate yourself, sentence by sentence, as a native speaker would say it. No online services, no scripts that translate. Write each file with the Write tool in one go.

Touch nothing else in the project: other languages, code and tests belong to others who are working at the same time. Do not run flutter.
