# DachsDeck 아이콘

[투명 PNG 원화](DachsDeck.png)는 내장 ImageGen으로 제작했습니다. DachsDeck의 두 창과 앞발 위치를 유지하고, DachsHouse와 DachsTerm 아이콘 원화의 닥스를 직접 참고해 얼굴과 털을 다시 그렸습니다.

빌드할 때 `Scripts/MakeIcon.swift`가 원화의 불투명한 영역을 찾은 후 DachsTerm과 같은 1024 × 1024 캔버스, 824 × 824 본체, 모서리 반경 185.4의 규격으로 내보냅니다. 앱 첫 화면과 검색 패널에서는 앱에 포함된 같은 ICNS 파일을 읽습니다.

## 최종 생성 프롬프트

```text
Use case: identity-preserve. Image 1 is the DachsDeck icon to edit. Images 2 (DachsHouse) and 3 (DachsTerm) show our SAME individual adult cream miniature long-haired dachshund. Replace ONLY the dog in 1 with that exact illustrated dog from 2 and 3. Focus on matching his actual face and pale coat. Keep the entire COMPOSITION of 1: mirror the dog in 2 so he is turned toward the RIGHT, looking a little up as in 1, a large chest-up portrait with one tiny cream front paw hooked over the mint window in exactly the same location. The face should be near a side profile in a gentle three-quarter turn like 2 mirrored. Copy 2's long slim tapered snout, small softly triangular dark brown nose, fine closed mouth, graceful shallow stop, gently sloping forehead, almond-shaped deep dark hazel eye with a thin dark lash line and one glint, the far eye just barely visible over the bridge of his long nose. Preserve his serene thoughtful adult expression. Copy the light IVORY BUTTERCREAM fur of 2 and 3, particularly their very pale softly feathered flowing ears, subtle pale champagne shadows, delicate fine pencil strokes and silky soft highlights. No orange ginger copper or reddish fur, no wide bulging eyes, cartoon smile, oversized nose or glossy 3D look. Keep the other elements of image 1 unchanged: same deep petrol-teal rounded-square tile, same scale, unchanged layered mint and periwinkle macOS window cards across the bottom with the same three cream dots, original foreground occlusion and proportions. No house, terminal, text, extra markings, objects or symbols. Output a single straight-on square macOS icon PNG. Transparent outer margin, clean edges, no surrounding glow or stray specks.
```
