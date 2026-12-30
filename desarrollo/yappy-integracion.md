# EJ Inspiration — Yappy Portal Web (preparación)
**Estado:** borrador en rama preview-dashboard-finanzas-fidelidad. No ejecutar con dinero real ni aplicar SQL sin probar en un proyecto de ensayo. El portal público sigue sin cobros. 
## Configuración
- Comercio: botón EJ Inspiration Portal Web en Yappy Comercial. Dominio exacto https://stephanypitano.com.
- Edge Function: ej-yappy-web (API de creación de orden y callback IPN GET). Configurar su URL exacta como YAPPY_IPN_URL.
- Secrets del servidor: YAPPY_MERCHANT_ID, YAPPY_SECRET, YAPPY_IPN_URL y YAPPY_ENABLED (false por defecto). Nunca almacenarlos en archivos fuente, HTML, logs, chat o localStorage. La clave secreta aún no se generó.
- La función requiere callback público GET con verificación propia HMAC; al desplegar, configurar gateway verify_jwt=false para esa función únicamente. No hacer llamadas reales sin preparar el checkout y el entorno de prueba.
## Contratos pendientes
1. Publicar únicamente el catálogo autorizado, con precios finales, costos, acabados y mapeo a inventario; actualmente la tabla de catálogo web está vacía.
2. El checkout debe validar en el servidor cada SKU, cantidades, personalización, stock, método de entrega y tarifa, fecha y horario de preparación, impuestos aplicables y datos del destinatario. Envíos nacionales/Urracá no se pueden cobrar hasta definir la tarifa. No confiar en el total del navegador.
3. Crear el pedido con canal Web mediante una operación atómica, reservar existencias en la misma transacción que crea el intento de pago y generar token aleatorio de 32 bytes como hex; guardar SHA-256 del token y entregar solo el token al comprador. La tabla de intents es privada, accesible desde backend únicamente. El borrador de pagos NO crea dicho pedido ni reserva todavía. Validar el nombre exacto usado por el dashboard para canal y estados.
4. El componente oficial del proveedor recibe transactionId/documentName/token tras iniciar el pago. No marcar cobrado por evento del navegador; consultar el estado mediante endpoint autenticado por token del checkout (a implementar).
5. Callback confirmado (E) registra cobro idempotente en la tabla existente; no duplica cobros por reenvío. No liberar/crear segundo intento automáticamente mientras el resultado sea incierto. Reconciliar cobros manuales concurrentes, impuestos, comisión real, estado, inventario, sello y alertas; agregar prueba de transacción concurrente antes de salir a producción.
6. Implementar notificación al personal y confirmación al cliente, sin exponer precios al destinatario.
7. Ejecutar pruebas UAT con credenciales del entorno de prueba solicitadas a soporte del proveedor. Validar rechazo de firma, expiración, concurrencia, replay, montos adulterados, discrepancia de inventario, costo de entrega pendiente, y cobro real únicamente después de autorización explícita.
## Verificaciones actuales
Se verificaron estructuras de tablas existentes, sintaxis JavaScript del portal de demostración y 7 comprobaciones de tarifas/métodos. No se ejecutó DDL, no se desplegó Edge Function, no se generaron credenciales ni se realizó una transacción. Pendiente prueba SQL y de integración en entorno aislado.
Documentación oficial: https://www.yappy.com.pa/comercial/desarrolladores/boton-de-pago-yappy-nueva-integracion/
