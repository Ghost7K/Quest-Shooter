# Quest-Shooter Project Summary

## Project Overview
**Quest-Shooter** is a VR military simulation for Meta Quest 3 built with Godot 4.3, targeting BF Bad Company 2 visual quality on Snapdragon XR2 Gen 2 processor.

**Location:** `/home/ghost/Nium/Quest-Shooter`

## Graphics Target: BF Bad Company 2 on Snapdragon/Quest 3

### Target Specifications
- **Platform:** Meta Quest 3 (Snapdragon XR2 Gen 2)
- **Resolution:** 2064×2208 per eye (90Hz/120Hz)
- **Visual Style:** BF Bad Company 2 era - photorealistic military aesthetic
- **Key Technologies:**
  - Godot 4.3 with Forward+ renderer
  - Jolt Physics for realistic destruction
  - Terrain3D (Zylann HeightMap) for 4x4km island
  - Effekseer for particle effects
  - Voxel Tools for destructible buildings/caves
  - Recast Navigation for AI pathfinding

### Performance Targets
| Metric | Target |
|--------|--------|
| FPS | 72/90/120 Hz (adaptive) |
| Render Resolution | Dynamic (1440p internal @ 4K/5K output) |
| Upscaling | FSR 2 / MetalFX |
| Triangle Budget | ~500k per frame |
| Draw Calls | <100 per frame |
| Memory | <2GB VRAM |

### Visual Features (BFBC2 Style)
- Photorealistic military environments
- Destructible buildings (Bad Company style)
- Dynamic weather (rain, fog, dust storms)
- Day/night cycle with volumetric lighting
- Realistic weapon ballistics & penetration
- Dust/debris particles on impact

## Project Structure

```
Quest-Shooter/
├── autoload/                 # Core singleton managers
│   ├── XRManager.gd         # OpenXR session for Quest 3
│   ├── PhysicsManager.gd    # Jolt Physics configuration
│   ├── NavigationManager.gd # Recast Navigation for AI
│   ├── TerrainManager.gd    # 4x4km heightmap terrain
│   ├── VoxelManager.gd      # Destructible voxels
│   ├── EffectManager.gd     # Particle effects (Effekseer/GPUParticles)
│   ├── GameManager.gd       # Game state, rounds, scoring
│   ├── InputManager.gd      # VR/Keyboard/Gamepad unified input
│   ├── WeaponManager.gd     # Ballistics, attachments, recoil
│   ├── AIManager.gd         # Soldier AI with behavior trees
│   ├── MultiplayerManager.gd # P2P/Relay/Dedicated server
│   └── MonitorAgent.gd      # Self-healing retry agent
├── scripts/
│   ├── core/                # GameManager, InputManager, MonitorAgent
│   ├── weapons/             # WeaponManager (18 weapons defined)
│   ├── ai/                  # AIManager (10 unit types, squads)
│   ├── network/             # MultiplayerManager
│   ├── entities/            # PlayerController, WeaponHolder, SpawnPoint
│   ├── maps/                # IslandMap (4x4km)
│   └── ui/                  # HUD (health, ammo, compass, killfeed)
├── scenes/
│   ├── main.tscn            # Main scene with all autoloads
│   ├── entities/            # Player, WeaponHolder, SpawnPoint
│   ├── maps/                # Island_4x4 (terrain, spawns, objectives)
│   └── ui/                  # HUD.tscn
├── addons/                  # Third-party extensions
│   ├── godot-jolt/          # Jolt Physics GDExtension
│   ├── zylann.hterrain/     # HeightMap terrain (Zylann)
│   ├── effekseer/           # Effekseer particles
│   └── zylann.voxel/        # Voxel Tools
├── resources/
│   ├── models/              # Weapons, terrain props
│   ├── materials/           # PBR materials
│   ├── audio/               # Weapon sounds, footsteps
│   ├── effects/             # Particle effects
│   └── ui/                  # Crosshair, fonts
└── project.godot            # Godot project config
```

## Key Systems Implemented

### 1. Jolt Physics (High-Performance)
- RigidBody3D, CharacterBody3D, VehicleBody3D
- SoftBody3D for cloth/ropes
- Breakable joints (hinge, slider, cone-twist, 6DOF)
- Deterministic mode for networking
- Collision layers: Player, Enemy, Projectile, Vehicle, Debris, Water, Climable, Destructible

### 2. Terrain System (4x4km Island)
- Heightmap-based with LOD streaming
- 5 material layers: Sand, Grass, Dirt, Rock, Snow
- Detail layers: Grass, Flowers, Rocks
- Hole system for caves/bunkers
- Runtime height modification (explosions, digging)

### 3. Voxel Destruction
- 32³ chunk system with LOD
- Block types: Air, Dirt, Stone, Wood, Concrete, Metal, Glass, Water, Bedrock
- Blast resistance per material
- Building foundations, walls, explosions

### 4. Weapon System (18 Weapons)
| Class | Weapons |
|-------|---------|
| Pistols | Glock 17, M1911 |
| SMGs | MP5, MP7 |
| Rifles | M4A1, AK-74, HK416 |
| Snipers | M110 SASS |
| DMRs | SCAR-H |
| LMGs | M249 SAW |
| Shotguns | M1014 |
| Launchers | RPG-7 |
| Melee | Combat Knife |
| Throwables | M67 Frag |

Features: Ballistics, penetration, recoil patterns, attachments, overheat, jamming

### 5. AI System (10 Unit Types)
- **Rifleman** - Standard infantry
- **Grenadier** - Grenade launcher
- **Medic** - Heal/revive
- **Engineer** - Repair/build/demolish
- **Sniper** - Precision/overwatch
- **Machine Gunner** - Suppression
- **Rocketeer** - Anti-vehicle
- **Leader** - Squad command
- **Driver/Pilot** - Vehicle operations
- **Civilian** - Non-combat

Behavior trees, squad formations (Wedge, Line, Column, Diamond), morale/suppression

### 6. Multiplayer Architecture
- ENet for LAN/Internet
- WebRTC Relay for NAT traversal (Quest 3)
- 32 players max
- 60Hz tick rate
- Entity interpolation
- Voice chat (Opus)

### 7. Monitor Agent (Self-Healing)
- Automatic retry with 10-minute delays
- Configurable max retries (infinite by default)
- Concurrent operation limiting
- Status reporting

## Integration with Multica

The project is accessible via Multica at:
- **Workspace:** `quest-shooter`
- **URL:** https://multica.bitblade.io/quest-shooter/
- **Issues:** 87 tracked (28 Todo, 8 In Progress, 49 In Review, 1 Done)
- **Prefix:** QS-

Key Issues:
- QS-86: 5K Monitor performance (43 FPS on M2 Max)
- QS-75: Online co-op over lobby code
- QS-77: VR feedback for Quest 3
- QS-79: Linux Wayland support

## Running the Project

```bash
cd /home/ghost/Nium/Quest-Shooter
/home/ghost/.local/bin/godot --editor
```

Or run headless:
```bash
/home/ghost/.local/bin/godot --headless
```

## Next Steps (Priority)

1. **Fix resource imports** - Create placeholder textures/fonts
2. **Compile GDExtensions** - Jolt, Voxel, Effekseer need building for Godot 4.3
3. **Test on Quest 3** - Deploy via ADB
4. **Profile Performance** - Target 72 FPS on XR2 Gen 2
5. **Implement FSR 2** - Dynamic resolution scaling
6. **Add weapon models** - Replace placeholders
7. **Build AI behaviors** - Complete behavior tree nodes
8. **Network stress test** - 32 player simulation

## Development Notes

- All scripts use `class_name` with `Script` suffix to avoid conflicts
- Autoloads use proper singletons (no class name collisions)
- Godot 4.3 API compliance (no deprecated calls)
- VR-first design with desktop fallback
- Modular architecture for easy testing

---

*Generated by AI Assistant - Quest-Shooter Project for Multica Workspace*