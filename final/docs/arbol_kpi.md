# Árbol de KPI — comercio exterior

Indicador principal: exportaciones mensuales FOB USD frente a la meta definida en `datos/metas.csv` e incorporada a `silver.metas`.

- Cumplimiento de meta (%) = FOB real comparable / meta positiva × 100.
  - Exportaciones FOB USD (todas las líneas válidas)
    - **Volumen (kg)**: peso positivo exportado. Dueño propuesto: Operaciones de comercio.
    - **Precio (USD/kg)**: FOB de líneas con peso válido / kg exportados. Dueño propuesto: Inteligencia comercial.
    - **Mezcla**: participación por capítulo SAC en peso y FOB. Dueño propuesto: Inteligencia comercial.
    - FOB de líneas sin peso positivo: se mide por separado para reconciliación; depende de calidad de la fuente. Dueño propuesto: Calidad de datos.
  - **Meta mensual por capítulo SAC**. Dueño propuesto: Planificación comercial. Se conserva el archivo oficial del grupo.
  - **Conversión GTQ**: FOB por tasa del día de aceptación, redondeado por línea; monitorear líneas sin tasa. Dueño propuesto: Finanzas.
- Indicadores de contexto: importaciones, balanza comercial, tamaño SCD2 de empresa, rectificaciones/anulaciones y frescura.

| Impulsor | Meta / criterio | Dueño propuesto |
|---|---|---|
| FOB mensual exportado USD | `silver.metas.meta_fob_usd` por mes y capítulo | Planificación comercial |
| Cumplimiento | 100% de la meta positiva existente; comparar solo capítulos con meta | Inteligencia comercial |
| Peso, precio y mezcla | No hay metas independientes documentadas; pendientes de autorización. Usar mes anterior como referencia, no como meta oficial | Operaciones e Inteligencia comercial |
| Tipo de cambio | Tasa vigente de la fuente; sin objetivo monetario inventado | Finanzas |
| Frescura | SLA establecido por plataforma: 45 min por lote | Ingeniería de datos |
| Calidad de tasa y peso | Propuesta de control: identificar y reducir registros faltantes/inválidos; objetivo cuantitativo pendiente | Calidad de datos |

Las metas de FOB empiezan en diciembre de 2026 según el contrato del integrante 1. No imputar metas históricas. Los datos son sintéticos; los dueños son roles propuestos que el grupo debe confirmar, no cargos reales ni metas aprobadas. Consultar el diccionario KPI para los semáforos propuestos y sus limitaciones.
