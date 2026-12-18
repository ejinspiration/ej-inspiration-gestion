# EJ VIP CLUB — versión de desarrollo (no publicar aún)

## Reglas aprobadas el 18-12-2026
- Membresía gratuita y un sello por compra pagada de al menos B/.5.00.
- Diez sellos permiten emitir un certificado de B/.10.00. Los sellos no vencen.
- Búsqueda por celular de Panamá, sin QR. Solo administradoras activas.
- Un pedido es un sello, sin importar abonos o importe superior a B/.5. No retroactividad: se admite la compra del mismo día que la inscripción.
- Si el pedido se cancela, elimina, queda impago o cambia su teléfono o valor por debajo de B/.5, su sello deja de ser válido. Los certificados emitidos quedan sujetos a revisión si faltan sellos; no se altera ninguna transacción histórica.

## Archivos
- `index.html`: únicamente añade el módulo al menú y carga `vip-admin.js`.
- `vip-admin.js`: búsqueda, activación, solicitud, órdenes elegibles, sellos, historial, certificados, enlaces privados y WhatsApp.
- `vip.html`: solicitud pública y tarjeta móvil con actualización del saldo al abrir, al pulsar actualizar y cada 30 segundos mientras está abierta.
- `ej-vip-club.sql`: candidato de migración aislado; crea un esquema privado, RPCs de alcance limitado y tablas separadas. No ejecutado en producción.

## Decisiones de implementación por revisar con Stephany
1. Para no depender de SMS de pago, el registro público es una solicitud. Ilianis confirma el nombre/teléfono en persona o por WhatsApp; luego activa y envía el enlace privado. El número por sí solo nunca da acceso a la tarjeta. El enlace puede invalidarse y regenerarse por una administradora. No hay mensajes automáticos.
2. El certificado se habilita al tener 10 sellos y se emite manualmente. El canje se registra con un nuevo pedido. El sistema NO modifica el descuento, cobros, caja ni contabilidad; confirmar primero tratamiento del certificado, saldo parcial, devoluciones y descuentos con la propietaria.
3. La página pública aún necesita protección anti-abuso (captcha o rate limit en una función de servidor) antes de abrir solicitudes al público. Confirmar privacidad y plazo de conservación de solicitudes; permitir eliminación bajo solicitud.
4. Apple/Google Wallet: los botones están deshabilitados deliberadamente. La tarjeta web no es un pase instalado en Wallet. Apple requiere cuenta de desarrollador, Pass Type ID, certificado de firma y flujo de actualización (HTTPS/APNs). Google requiere cuenta de emisor, acceso a producción, identidad de servicio y clases/objetos de fidelidad actualizables. No guardar claves de firma en Git ni en el navegador. Revisar Samsung Wallet directo por separado; Google Wallet puede ser alternativa en dispositivos compatibles.

## Antes de activar
- Confirmar rama de revisión; no unir a main hasta que la migración se pruebe y sea aprobada.
- Ejecutar migración en un proyecto de prueba con esquema equivalente, usando pedidos y cobros ficticios y una cuenta administradora de prueba.
- Verificar que el esquema privado NO esté incluido en los esquemas expuestos del proyecto.
- Desde anon: solicitud válidamente formada; número repetido no modifica registro; sólo token aleatorio consulta saldo; intento staff devuelve denegación; no acceso directo a tablas ni lista de miembros.
- Desde administradora: buscar número normalizado, activar después de confirmar titular, enlace de tarjeta; reemitir e invalidar el anterior.
- Registrar casos B/.4.99, B/.5.00; dos abonos que completan pago (un único sello); pedido sin saldo cancelado; otro teléfono; pedidos previos; repetición y concurrencia; 10 sellos; emitir una sola recompensa; intento de canje repetido; anulación/edición con sello; que el saldo se actualice en tarjeta.
- Probar enlaces reales desde iPhone y Android, interfaz móvil, navegación del módulo y conservación de todos los demás módulos.
- Validar los asesores de seguridad de Supabase; aplicar migración a producción solo tras aprobación; luego unir rama a main.
- Habilitar pases nativos solo después de realizar emisión y actualización de prueba en cada plataforma.

## Validaciones realizadas
- Inspección del esquema real de pedidos, cobros, clientes y permisos; revisión de integración mínima con el index existente.
- Comprobación de sintaxis JavaScript con Node de ambos scripts nuevos.
- No se ha ejecutado la migración ni probado contra la base de datos; el navegador local no dispone de binario funcional. No se afirma que esté listo para producción.
