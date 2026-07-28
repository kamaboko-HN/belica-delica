extends Node3D

@onready var template_box: Node3D = $Exp_Tile

@export var grid_width:int = 10
@export var grid_height:int = 8
@export var grids = []
@export var origin_position:Vector3 = Vector3(0.0, 0.0, 0.0)
@export var cell_size:float = 1.1

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	
	origin_position = Vector3(
		origin_position.x - (grid_width * cell_size / 2) + cell_size / 2,
		origin_position.y,
		origin_position.z - (grid_height * cell_size /2) + cell_size / 2
	)
	template_box.hide()
	
	for y in range(grid_height):
		var row = []
		for x in range(grid_width):
			var new_box:Node3D = template_box.duplicate() as Node3D
			get_parent().add_child.call_deferred(new_box)
			new_box.position = Vector3(origin_position.x + x * cell_size, 0, origin_position.z + y * cell_size)
			new_box.name = "Box_%d_%d" % [y, x]
			new_box.show()
			row.append(new_box)
			
		grids.append(row)
