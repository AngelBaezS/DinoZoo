# Dinosaurios Editables en Blender 5.2 (`blender_dinosaurios/`)

Cada archivo `.blend` contiene el dinosaurio completo listo para editar en Blender **sin modificar todavía** los `.glb` de Godot (`assets/modelos/*.glb`).

## Qué incluye cada `.blend`
- **Colección `Dinosaurio`**: Armature (`show_in_front = True`) + Malla con pesos intactos.
- **Todas las animaciones originales a 24 FPS**: Guardadas con `Fake User` en el **Dope Sheet -> Action Editor** y en **NLA Tracks**, con la animación `Idle` activa al abrir.
- **Texturas 4K PBR enlazadas**: Conectadas de forma relativa a `../assets/modelos/pbr/<Especie>/` (`albedo`, `normal`, `orm`).
- **Colección `Studio_NoExport`**: Luces de estudio y cámara `Studio_Cam` encuadrada al modelo (solo para vista previa en Blender; no forma parte de la colección `Dinosaurio`).
- **`.gdignore`**: Presente en esta carpeta para que Godot ignore estos `.blend` y no duplique recursos.

## Reglas importantes al editar (para mantener compatibilidad con Godot)
1. **No renombres los clips de animación** en el Action Editor ni los huesos principales usados por IA (`Head`, `Jaw`, `Tail*`, etc.).
2. Puedes editar la **geometría/escultura/UVs**, pintar/reemplazar texturas, ajustar pesos o modificar/mejorar los **keyframes** de cualquier animación en Pose Mode.
3. Si añades o subdivides geometría en un dinosaurio con rig, asegúrate de conservar el modificador `Armature` y los `Vertex Groups`.
4. Cuando termines de editar uno o varios `.blend`, avísame para exportarlos a `assets/modelos/<Especie>.glb` preservando materiales PBR y suavizado de normales.

## Inventario de los 15 Dinosaurios

| Archivo `.blend` | Huesos | Vértices | Caras | Animación Inicial | Clips de Animación (nombres exactos en Godot) |
|---|---:|---:|---:|---|---|
| `Aquilops.blend` | 26 | 7696 | 2566 | `Aquilo_Idle_loop` | `Aquilo_Alerta`, `Aquilo_Buscar_Comida`, `Aquilo_Caminar_loop`, `Aquilo_Comer`, `Aquilo_Idle_loop` |
| `Carnotaurus.blend` | 27 | 58350 | 19452 | `Carno_Idle_loop` | `Carno_Buscar_Comida`, `Carno_Caminar_loop`, `Carno_Coletear`, `Carno_Comer`, `Carno_Idle_loop`, `Carnotaurus_Test_Rig` |
| `Elasmosaurus.blend` | 22 | 10371 | 3457 | `Elasmo_Idle_loop` | `Elasmo_Buscar_Comida`, `Elasmo_Comer`, `Elasmo_Idle_loop`, `Elasmo_Nadar_loop`, `Elasmo_Respirar` |
| `Erlikosaurus.blend` | 35 | 30384 | 10298 | `Erliko_Idle_loop` | `Erliko_Buscar_Comida`, `Erliko_Caminar_loop`, `Erliko_Coletear`, `Erliko_Comer`, `Erliko_Idle_loop` |
| `Espinosaurio.blend` | 29 | 34488 | 11724 | `Espino_Idle_loop` | `Espino_Buscar_Comida`, `Espino_Caminar_loop`, `Espino_Comer`, `Espino_Idle_loop`, `Espino_Pescar` |
| `Estegosaurio.blend` | 27 | 25525 | 8509 | `Estego_Idle_loop` | `Estego_Buscar_Comida`, `Estego_Caminar_loop`, `Estego_Coletear`, `Estego_Comer`, `Estego_Idle_loop` |
| `Euoplocephalus.blend` | 33 | 19466 | 6492 | `Euoplo_Idle_loop` | `amenaza_coletazo`, `Euoplo_Buscar_Comida`, `Euoplo_Caminar_loop`, `Euoplo_Coletear`, `Euoplo_Comer`, `Euoplo_Idle_loop` |
| `Liopleurodon.blend` | 18 | 10404 | 3468 | `Lio_Idle_loop` | `Lio_Buscar_Comida`, `Lio_Comer`, `Lio_Embestida`, `Lio_Idle_loop`, `Lio_Nadar_loop` |
| `Mosasaurus.blend` | 25 | 44716 | 14908 | `Mosa_Idle_loop` | `Mosa_Buscar_Comida`, `Mosa_Comer`, `Mosa_Idle_loop`, `Mosa_Nadar_loop`, `Mosa_Salto` |
| `Pachycephalosaurus.blend` | 27 | 17890 | 6046 | `Pachy_Idle_loop` | `Pachy_Buscar_Comida`, `Pachy_Cabezazo`, `Pachy_Caminar_loop`, `Pachy_Comer`, `Pachy_Idle_loop` |
| `Quetzalcoatlus.blend` | 39 | 30975 | 10325 | `Quetzal_Idle_loop` | `Quetzal_Buscar_Comida`, `Quetzal_Caminar_loop`, `Quetzal_Comer`, `Quetzal_Idle_loop`, `Quetzal_Volar_loop`, `Quetzalcoatlus_Test_Rig` |
| `T-rex.blend` | 48 | 18284 | 6184 | `TRex_Idle` | `TRex_Buscar_Comida`, `TRex_Caminar`, `TRex_Caminar_Correr_Tomar`, `TRex_Comer`, `TRex_Idle`, `TRex_Rugir` |
| `Titanosaurus.blend` | 35 | 10029 | 3415 | `idle_loop` | `caminar_loop`, `comer`, `identificar_comida`, `idle_loop`, `llamado` |
| `Triceratops.blend` | 32 | 18881 | 6335 | `Tri_Idle_loop` | `Tri_Buscar_Comida`, `Tri_Caminar_loop`, `Tri_Comer`, `Tri_Cornada`, `Tri_Idle_loop`, `Triceratops_Test_Rig` |
| `Velociraptor.blend` | 29 | 21940 | 7314 | `Veloci_Idle_loop` | `Veloci_Buscar_Comida`, `Veloci_Caminar_loop`, `Veloci_Comer`, `Veloci_Correr_loop`, `Veloci_Idle_loop` |
