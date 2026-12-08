@tool
extends Node

func _ready() -> void:
	_create_resources()
	get_tree().quit()

func _create_resources() -> void:
	# Create crosshair dot
	var img = Image.new()
	img.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for x in range(14, 18):
		for y in range(14, 18):
			img.set_pixel(x, y, Color(1, 1, 1, 1))
	var tex = ImageTexture.create_from_image(img)
	ResourceSaver.save(tex, "res://resources/ui/crosshair_dot.tres")
	
	# Crosshair circle
	var img2 = Image.new()
	img2.create(64, 64, false, Image.FORMAT_RGBA8)
	img2.fill(Color(0, 0, 0, 0))
	for angle in range(0, 360, 2):
		var rad = deg_to_rad(angle)
		var x = int(32 + 28 * cos(rad))
		var y = int(32 + 28 * sin(rad))
		if x >= 0 and x < 64 and y >= 0 and y < 64:
			img2.set_pixel(x, y, Color(1, 1, 1, 0.8))
	var tex2 = ImageTexture.create_from_image(img2)
	ResourceSaver.save(tex2, "res://resources/ui/crosshair_circle.tres")
	
	# Create a simple font
	var font = FontFile.new()
	ResourceSaver.save(font, "res://resources/fonts/main_font.tres")
	
	print("Resources created successfully")