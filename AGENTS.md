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

## 2. Verificación, Git y seguridad

- Antes de commitear cambios de código, verificar `node --check server.js`, `npm test`, `npm run build` y `npm run lint:rules` sin errores. Si se modifica `firestore.rules`, auditar antes con `firebase-rules-auditor` (puntaje >= 4).
- Tras verificar cambios en este repositorio, hacer `git commit` y `git push` automáticamente a `origin` salvo indicación en contrario.
- Nunca commitear archivos sensibles (`.env*`, `MAPILLARY_ACCESS_TOKEN`, `ADMIN_API_KEY` o credenciales) y mantener atribución visible de Mapillary (`CC BY-SA 4.0`, ToS § 11).
