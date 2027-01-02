---
description: Reglas operativas de GPS_Parking (ecosistema Baquía) y registro centralizado de futuras modificaciones e ideas en "Futuras modificaciones y Roadmap Pro — Ecosistema Baquía.md".
---
# Reglas del repositorio — `GPS_Parking` (Ecosistema Baquía)

## 1. Registro de futuras modificaciones, ideas a posterior y features Pro (obligatorio)

Toda mejora planificada, idea de producto, modificación postergada o futura funcionalidad Pro relacionada con **`GPS_Parking`** debe detallarse en el documento persistente del proyecto:

- **Documento maestro:** `Futuras modificaciones y Roadmap Pro — Ecosistema Baquía.md`
- **Ruta montada en el entorno del proyecto:** `/home/antigravity/upload/Futuras modificaciones y Roadmap Pro — Ecosistema Baquía.md`

Al agregar o actualizar un ítem:
1. Leer primero el documento vigente para evitar duplicados.
2. Registrar el ítem con formato checklist (`- [ ] **Título:**`) y detalle técnico/funcional en la sección correspondiente (Sección 1 para modificaciones próximas, Sección 3 para futuras features Pro en la tabla y checklist de `GPS_Parking`, o Sección 4 para iniciativas mayores como Modo Repartidores).
3. Marcar como `- [x]` cualquier ítem del documento que se implemente y actualizar la fecha en `Última actualización:`.
4. **Persistir en el proyecto:** guardar la copia actualizada en `/home/antigravity/Futuras modificaciones y Roadmap Pro — Ecosistema Baquía.md` y re-adjuntarla con `attach_project_resource` (`type: "user/file"`, `display_name: "Futuras modificaciones y Roadmap Pro — Ecosistema Baquía.md"`) para que persista entre conversaciones.
5. No crear archivos paralelos de roadmap o pendientes dentro de este repositorio salvo pedido expreso del usuario.

## 2. Paridad obligatoria entre Web y APK Android (regla del repositorio)

Todos los cambios de funcionamiento, reglas de negocio, capas del mapa, estilos, popups/fichas, preferencias y datos en **`GPS_Parking`** deben mantenerse **sincronizados entre la versión Web (`src/`) y la app Android nativa (`mobile/`)**:

- Cualquier mejora funcional, corrección de datos/capas o ajuste de UX que aplique a ambas plataformas debe implementarse en **ambas** en el mismo ciclo de cambios.
- Si una funcionalidad corresponde explícitamente a una fase posterior de `Plan Flutter Android — GPS_Parking.md` (por ejemplo, pantalla completa de Ajustes en Fase 3 o Firebase/Comunidad en Fase 4), dejarla registrada en esa fase del plan para no perder paridad al ejecutarla.

## 3. Verificación, Git y seguridad

- Antes de commitear cambios de código, verificar `node --check server.js`, `npm test`, `npm run build` y `npm run lint:rules` (más `flutter analyze` y `flutter test` en `mobile/` si hubo cambios móviles) sin errores. Si se modifica `firestore.rules`, auditar antes con `firebase-rules-auditor` (puntaje >= 4).
- Tras verificar cambios en este repositorio, hacer `git commit` y `git push` automáticamente a `origin` salvo indicación en contrario.
- Nunca commitear archivos sensibles (`.env*`, `mobile/android/key.properties`, `*.jks`, `*.keystore`, `MAPILLARY_ACCESS_TOKEN`, `ADMIN_API_KEY` o credenciales) y mantener atribución visible de Mapillary (`CC BY-SA 4.0`, ToS § 11).

## 4. Compilación y subida automática del APK y documentos en Google Drive (obligatorio)

Cada vez que se realicen cambios que afecten la app Android en `mobile/` (`mobile/lib/`, `mobile/android/`, `mobile/pubspec.yaml`, `mobile/assets/`, etc.), tras verificar tests y hacer push, compilar y actualizar automáticamente el APK release `arm64-v8a` en la carpeta **`Baquia`** de Google Drive (salvo indicación contraria del usuario):

- **Carpeta compartida en Drive (`Gemini/Baquia`):** `Baquia` — ID `1u0Up2iTcEGPLz2zQY14zEk2QfmRd20HZ` (`https://drive.google.com/drive/folders/1u0Up2iTcEGPLz2zQY14zEk2QfmRd20HZ`). Esta es la carpeta oficial del ecosistema tanto para **APKs** como para **intercambiar documentos** con el usuario.
- **Archivo en Drive:** `GPS_Parking_v1.0.0_arm64-v8a.apk` (ID: `1qe2Z4SJzvK9Me4xQAq-ForMqdym0YeIJ`)
- **Comando de compilación (dentro de `mobile/`):** `flutter build apk --release --target-platform android-arm64`
- **Actualización in-place (misma versión):**
  ```bash
  gdrive mutate update 1qe2Z4SJzvK9Me4xQAq-ForMqdym0YeIJ mobile/build/app/outputs/flutter-apk/app-release.apk --mime-type "application/vnd.android.package-archive"
  ```
- Si cambia la versión en `mobile/pubspec.yaml`, renombrar o subir con el nombre `GPS_Parking_v<version>_arm64-v8a.apk` dentro de la misma carpeta `Baquia` (`1u0Up2iTcEGPLz2zQY14zEk2QfmRd20HZ`) y actualizar el ID aquí y en el skill `gps-parking-git-workflow`.
- Si `gdrive` no está conectado en el entorno actual, avisar al usuario claramente.

## 4. Sincronización obligatoria de idiomas (ES / EN / PT)

- Todo texto visible para el usuario nuevo o modificado en Web (`src/`) o APK Android (`mobile/`) debe mantenerse **sincronizado en todos los idiomas soportados (`es`, `en` y `pt`)** en el mismo commit.
- Prohibido usar ternarios binarios `en ? ... : es` que hagan caer portugués en español: usar siempre catálogos i18n centralizados o un `switch` exhaustivo por idioma.
- Mantener en verde los tests automáticos de paridad de traducciones.

