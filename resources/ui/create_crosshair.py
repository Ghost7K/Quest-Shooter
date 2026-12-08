import sys
sys.path.insert(0, '/home/ghost/.local/lib/python3.11/site-packages')

# Create crosshair textures using Godot
import subprocess

script = '''
var img = Image.new()
img.create(32, 32, false, Image.FORMAT_RGBA8)
img.fill(Color(0, 0, 0, 0))

# Draw a simple crosshair dot
for x in range(14, 18):
    for y in range(14, 18):
        img.set_pixel(x, y, Color(1, 1, 1, 1))

var tex = ImageTexture.create_from_image(img)
ResourceSaver.save(tex, "res://resources/ui/crosshair_dot.tres")
print("Created crosshair_dot.tres")

# Crosshair circle
var img2 = Image.new()
img2.create(64, 64, false, Image.FORMAT_RGBA8)
img2.fill(Color(0, 0, 0, 0))

# Draw circle outline
for angle in range(0, 360, 2):
    var rad = deg_to_rad(angle)
    var x = int(32 + 28 * cos(rad))
    var y = int(32 + 28 * sin(rad))
    if x >= 0 and x < 64 and y >= 0 and y < 64:
        img2.set_pixel(x, y, Color(1, 1, 1, 0.8))

var tex2 = ImageTexture.create_from_image(img2)
ResourceSaver.save(tex2, "res://resources/ui/crosshair_circle.tres")
print("Created crosshair_circle.tres")
'''

result = subprocess.run(['/home/ghost/.local/bin/godot', '--headless', '-e', script], capture_output=True, text=True, timeout=60)
print(result.stdout)
print(result.stderr)
