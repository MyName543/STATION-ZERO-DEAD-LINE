extends Node
## Шина событий. Системы не вызывают друг друга напрямую: UI и звук слушают сигналы.

signal resources_changed(resources: Dictionary)
signal modules_changed()
signal people_changed()
signal time_changed(day: int, hour: int)
signal log_added(text: String, kind: String)
signal task_board_changed()
signal game_loaded()
signal raid_finished(success: bool, loot: Dictionary)
signal weather_changed(weather: String, temperature: float)
signal inventory_changed()
signal pet_changed()
signal farm_changed()
