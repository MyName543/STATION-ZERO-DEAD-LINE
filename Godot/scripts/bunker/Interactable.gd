class_name Interactable
extends Node3D
## Точка взаимодействия в мире. Игрок видит подсказку и нажимает E.
## Обработчик назначается тем, кто строит объект.

@export var prompt := "Осмотреть"
@export var radius := 2.8
@export var kind := "generic"

var handler: Callable


func _ready() -> void:
	add_to_group("interactable")


func interact(player: Node) -> void:
	if handler.is_valid():
		handler.call(player)
