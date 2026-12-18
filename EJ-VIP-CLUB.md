# EJ VIP CLUB — piloto privado aprobado

## Reglas aprobadas el 18-12-2026
- Membresía gratuita y un sello por compra pagada de al menos B/.5.00.
- Diez sellos permiten emitir un certificado de B/.10.00. Los sellos no vencen.
- Búsqueda por celular de Panamá, sin QR. Solo administradoras activas.
- Un pedido es un sello, sin importar abonos o importe superior a B/.5. No retroactividad: se admite la compra del mismo día que la inscripción.
- Si el pedido se cancela, elimina, queda impago o cambia su teléfono o valor por debajo de B/.5, su sello deja de ser válido. Los certificados emitidos quedan sujetos a revisión si faltan sellos; no se altera ninguna transacción histórica.

## Piloto privado
- Las inscripciones públicas están cerradas desde la base de datos y la interfaz; no se recopilan datos de nuevos visitantes.
- Solo las dos administradoras activas existentes (Stephany e Ilianis) quedan autorizadas para el piloto. Cada una registra su propio número confirmado y puede tener una tarjeta piloto. No se crean cuentas, membresías, pedidos ni cobros ficticios en producción.
- Desde Gestión → EJ VIP CLUB, iniciar sesión con la cuenta habitual, registrar el celular propio y compartir el enlace privado por WhatsApp. La apertura al público requiere aprobación posterior y un cambio explícito de configuración.
- La tarjeta es web; WhatsApp se abre con el mensaje preparado, y la administradora pulsa Enviar. No se usa WhatsApp API, Wallet de Apple/Google ni un servicio de suscripción.

## Archivos
- `index.html`: únicamente añade el módulo al menú y carga `vip-admin.js`.
- `vip-admin.js`: búsqueda, activación, solicitud, órdenes elegibles, sellos, historial, certificados, enlaces privados y WhatsApp.
- `vip/index.html`: solicitud pública y tarjeta móvil; consulta saldo al abrir, recuperar foco, pulsar actualizar y cada 30 segundos mientras está abierta.
- `vip.html`: redirección de enlaces previos, conserva el fragmento privado.
- `vip/manifest.webmanifest`, `vip/sw.js` e iconos: aplicación web opcional en pantalla de inicio, con almacenamiento local explícito y caché de archivos estáticos aislada de Gestión.
- `tests/vip-web.test.cjs`: prueba sin red de mensaje, sello visible, guardado, recuperación, revocación y aislamiento. Ejecutar `node tests/vip-web.test.cjs`.
- `ej-vip-club.sql`: candidato de migración aislado; crea un esquema privado, RPCs de alcance limitado y tablas separadas. No ejecutado en producción.

## Decisiones de implementación por revisar con Stephany
1. Para no depender de SMS de pago, el registro público es una solicitud. Ilianis confirma el nombre/teléfono en persona o por WhatsApp; luego activa y envía el enlace privado. El número por sí solo nunca da acceso a la tarjeta. El enlace puede invalidarse y regenerarse por una administradora. No hay mensajes automáticos: al acreditar un sello, el botón Enviar actualización por WhatsApp abre el chat con el saldo real y el mismo enlace privado. Ilianis revisa y pulsa Enviar desde su WhatsApp habitual. En búsquedas normales y otros movimientos no se afirma falsamente que se acaba de acreditar un sello.
2. El certificado se habilita al tener 10 sellos y se emite manualmente. El canje se registra con un nuevo pedido. El sistema NO modifica el descuento, cobros, caja ni contabilidad; confirmar primero tratamiento del certificado, saldo parcial, devoluciones y descuentos con la propietaria.
3. Las solicitudes anónimas tienen una protección básica de volumen sin proveedores de pago: máximo 30 solicitudes pendientes nuevas por hora y máximo 100 pendientes. No prueba la identidad ni evita todos los ataques; la administradora verifica el teléfono y se ofrece contacto por WhatsApp si se alcanza el límite. Confirmar privacidad, conservación y eliminación de solicitudes antes de abrir al público.
4. Alternativa aprobada: tarjeta propia accesible por WhatsApp, sin Apple/Google/Samsung Wallet ni suscripciones. El acceso opcional desde inicio usa la PWA de `vip/`; no necesita app de la tienda. Guardar la tarjeta en el dispositivo exige pulsar el botón explícito; se guarda solamente el token privado, no el saldo ni nombre. En algunos teléfonos el navegador y la PWA no comparten almacenamiento: si es necesario, pegar de nuevo el enlace de WhatsApp en «¿Ya eres miembro?», y luego guardar. La tarjeta en línea siempre es la fuente oficial y no presenta un saldo antiguo como actualizado.

## Antes de activar
- Confirmar rama de revisión; no unir a main hasta que la migración se pruebe y sea aprobada.
- Ejecutar migración en un proyecto de prueba con esquema equivalente, usando pedidos y cobros ficticios y una cuenta administradora de prueba.
- Verificar que el esquema privado NO esté incluido en los esquemas expuestos del proyecto.
- Desde anon: solicitud válidamente formada; número repetido no modifica registro; sólo token aleatorio consulta saldo; intento staff devuelve denegación; no acceso directo a tablas ni lista de miembros.
- Desde administradora: buscar número normalizado, activar después de confirmar titular, enlace de tarjeta; reemitir e invalidar el anterior.
- Registrar casos B/.4.99, B/.5.00; dos abonos que completan pago (un único sello); pedido sin saldo cancelado; otro teléfono; pedidos previos; repetición y concurrencia; 10 sellos; emitir una sola recompensa; intento de canje repetido; anulación/edición con sello; que el saldo se actualice en tarjeta.
- Probar enlaces reales desde iPhone y Android, interfaz móvil, navegación del módulo y conservación de todos los demás módulos.
- Validar los asesores de seguridad de Supabase; aplicar migración a producción solo tras aprobación; luego unir rama a main.
- Probar la instalación en Safari iPhone y Chrome/Samsung Internet Android reales, reapertura tras reinicio, recuperación si no se comparte almacenamiento, revocación del enlace, modo sin conexión y volver a conectar. No contratar plataformas de billetera ni mensajería. No se requiere notificación ni envío automático.

## Validaciones realizadas
- Inspección del esquema real de pedidos, cobros, clientes y permisos; revisión de integración mínima con el index existente.
- Comprobación de sintaxis JavaScript con Node de los scripts admin, tarjeta y service worker; prueba de regresión con DOM simulado sin datos reales ni mensajes enviados. Verificadas dimensiones de iconos PNG y manifest.
- La suite aislada prueba PostgreSQL 17 y Chromium con API simulada; su ejecución se exige antes del despliegue. La comprobación física en iPhone y Android sigue pendiente.

## Prueba de integración aislada
- `.github/workflows/vip-tests.yml` ejecuta los tests de navegador simulado y PostgreSQL 17 en un contenedor temporal de GitHub; no utiliza credenciales ni tablas de producción. Solo se ejecuta al modificar la rama de desarrollo.
- Los fixtures `tests/vip-db-fixture.sql` y `tests/vip-db.test.sql` contienen datos ficticios. Nunca ejecutar la fixture en producción. 
- El canje debe referirse a un pedido creado después de emitir el certificado, no solo a uno con la misma fecha. El selector de pedidos se filtra de acuerdo con esta regla.
