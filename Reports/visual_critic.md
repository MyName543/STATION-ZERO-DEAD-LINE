# STATION ZERO: DEAD LINE — визуальный критик

Дата: 2026-11-29T01:59:02

## Сводка

- Кадров: **12**
- Провалов: **0**
- Критических: **0**
- Предупреждений: **0**
- Контактный лист: `Reports\visual_contact_sheet.png`

## Кадры

### Главное меню (`01_menu.png`)

Яркость: mean=0.079, p05=0.023, p95=0.171, std=0.079

- [x] Средняя яркость — 0.079
- [x] Есть светлые акценты — p95=0.171
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9

### Настройки (`02_settings.png`)

Яркость: mean=0.052, p05=0.015, p95=0.136, std=0.056

- [x] Средняя яркость — 0.052
- [x] Есть светлые акценты — p95=0.136
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9

### Бункер (`03_bunker.png`)

Яркость: mean=0.215, p05=0.039, p95=0.429, std=0.157

- [x] Средняя яркость — 0.215
- [x] Есть светлые акценты — p95=0.429
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Контраст заголовка HUD — 6.7:1 (норма >= 4.5:1)
- [x] Подсказка не обрезана сверху — ярких пикселей в кромке: 0.0000

### Пауза в бункере (`04_bunker_pause.png`)

Яркость: mean=0.085, p05=0.022, p95=0.171, std=0.059

- [x] Средняя яркость — 0.085
- [x] Есть светлые акценты — p95=0.171
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9

### Перегон (`05_transit.png`)

Яркость: mean=0.197, p05=0.054, p95=0.405, std=0.119

- [x] Средняя яркость — 0.197
- [x] Есть светлые акценты — p95=0.405
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9

### Прибытие состава (`06_transit_arrived.png`)

Яркость: mean=0.194, p05=0.054, p95=0.395, std=0.115

- [x] Средняя яркость — 0.194
- [x] Есть светлые акценты — p95=0.395
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Кнопка выхода видна — p99=0.53

### Вылазка (`07_expedition.png`)

Яркость: mean=0.260, p05=0.118, p95=0.500, std=0.150

- [x] Средняя яркость — 0.260
- [x] Есть светлые акценты — p95=0.500
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Контраст заголовка HUD — 8.6:1 (норма >= 4.5:1)
- [x] Прицел меняет кадр — изменено 53.1% пикселей
- [x] Прицел заметно смещает камеру — средняя разница 0.101

### Вылазка: прицел (`08_expedition_aim.png`)

Яркость: mean=0.273, p05=0.107, p95=0.668, std=0.171

- [x] Средняя яркость — 0.273
- [x] Есть светлые акценты — p95=0.668
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Контраст заголовка HUD — 8.6:1 (норма >= 4.5:1)

### Пауза в вылазке (`09_expedition_pause.png`)

Яркость: mean=0.088, p05=0.038, p95=0.194, std=0.052

- [x] Средняя яркость — 0.088
- [x] Есть светлые акценты — p95=0.194
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9

### Заправка (`10_gas_station.png`)

Яркость: mean=0.258, p05=0.106, p95=0.496, std=0.150

- [x] Средняя яркость — 0.258
- [x] Есть светлые акценты — p95=0.496
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Контраст заголовка HUD — 7.9:1 (норма >= 4.5:1)
- [x] Площадка читается в центре — std=0.178

### Дома (`10_houses.png`)

Яркость: mean=0.259, p05=0.105, p95=0.560, std=0.155

- [x] Средняя яркость — 0.259
- [x] Есть светлые акценты — p95=0.560
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Контраст заголовка HUD — 8.7:1 (норма >= 4.5:1)
- [x] Площадка читается в центре — std=0.186

### Торговый центр (`10_mall.png`)

Яркость: mean=0.252, p05=0.102, p95=0.526, std=0.152

- [x] Средняя яркость — 0.252
- [x] Есть светлые акценты — p95=0.526
- [x] Нет полностью чёрных третей кадра — чёрных ячеек: 0/9
- [x] Контраст заголовка HUD — 8.9:1 (норма >= 4.5:1)
- [x] Площадка читается в центре — std=0.185

## Как читать отчёт

- `[ ]` — эвристика не прошла; смотри кадр и решай, баг это или замысел.
- Контраст HUD считается по формуле WCAG: 4.5:1 — комфортный минимум для мелкого текста.
- «Нет чёрных третей» — мягкая проверка: в бункере ночь может быть замыслом.
- Разница 07/08 доказывает, что прицел действительно меняет камеру, а не только HUD.

## Лог запуска

```
Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org
OpenGL API 3.3.0 - Build 27.20.100.8984 - Compatibility - Using Device: Intel - Intel(R) UHD Graphics

SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/01_menu.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/02_settings.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/03_bunker.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/04_bunker_pause.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/05_transit.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/06_transit_arrived.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/07_expedition.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/08_expedition_aim.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/10_gas_station.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/10_mall.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/10_houses.png
SHOT: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots/09_expedition_pause.png
SHOTS: C:\Users\ALEXANDER\Downloads\STATION ZERO DEAD LINE\Reports\visual_shots
```
