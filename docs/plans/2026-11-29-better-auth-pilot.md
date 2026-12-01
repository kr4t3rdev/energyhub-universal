# Piloto local de Better Auth

Estado: en curso. Este documento registra la transición local y no autoriza
despliegues ni conexiones a Railway.

## Estado del entorno local

- Se generó el SQL con `better-auth/db/migration` de Better Auth 1.7.29 y se
  revisaron las 12 tablas y 18 índices. Se aplicó en una sola transacción a
  `energyhub_better_auth_local` en `127.0.0.1:5433`. Al comparar nuevamente con
  la configuración del piloto no quedaron cambios pendientes. El SQL generado
  está en `.local/better-auth-1.7.29.sql`.
- Se verificó en PostgreSQL el registro de `EnergyHub iOS local` como cliente
  nativo sin secreto, con PKCE obligatorio, vinculado a
  `https://api.energyhub.local` (RS256, 300 segundos).
- El iPhone físico volvió a estar disponible y emparejado en `devicectl`.
  Desde el Mac se verificaron discovery, JWKS, login de una cuenta sintética,
  consentimiento y canje del código con PKCE. Better Auth devolvió un access
  token `at+jwt` RS256 de 300 segundos y un refresh token. Falta habilitar HTTPS
  local de confianza para el dispositivo y verificar desde la app la membresía
  `owner`, el sitio y el aislamiento.

## Decisiones de seguridad

- Auth0 sigue disponible como proveedor seleccionado por `AUTH_PROVIDER=auth0`.
- Better Auth se selecciona explícitamente con `AUTH_PROVIDER=better-auth`;
  `BETTER_AUTH_ISSUER` y `BETTER_AUTH_AUDIENCE` no sustituyen ni renombran
  `AUTH0_ISSUER` y `AUTH0_AUDIENCE`.
- La API acepta solo access tokens JWT con `typ=at+jwt`, algoritmo RS256,
  firma verificada mediante discovery/JWKS del issuer Better Auth, audiencia
  configurada, issuer coincidente y claims temporales válidos. Los ID tokens,
  tokens de sesión y JWTs firmados con otro algoritmo no son tokens de API.
- El runtime del API continúa resolviendo membresías por el `sub` ya validado.
  Roles y organizaciones nunca se aceptan desde claims controlables por el
  cliente.
- El flujo iOS será cliente público OAuth con Authorization Code + PKCE S256 y
  callback exacto `com.energyhub.universal://oauth/callback`; no tendrá client
  secret.
- El registro dinámico de clientes y el registro público de usuarios
  permanecerán desactivados.

## Configuración local

1. Crear una base Better Auth local dedicada, con credencial propia y sin usar
   `DATABASE_URL`, `ADMIN_DATABASE_URL` ni `MIGRATION_DATABASE_URL` del backend.
2. Copiar `apps/web/.env.example` a un fichero local ignorado por Git y
   configurar `BETTER_AUTH_URL`, una clave `BETTER_AUTH_SECRET` de al menos 32
   caracteres, `BETTER_AUTH_DATABASE_URL` y el identificador de recurso API.
3. Configurar el API local con `AUTH_PROVIDER=better-auth`,
   `BETTER_AUTH_ISSUER` igual al issuer publicado por Better Auth y
   `BETTER_AUTH_AUDIENCE` igual al recurso pedido por iOS.
4. Si el issuer de desarrollo usa HTTP, debe ser una IP literal de loopback y
   el API también debe escuchar solo en loopback.
5. Generar y revisar el esquema/migraciones Better Auth antes de aplicar nada.
   No se han aplicado migraciones en esta fase local.
6. Para una build iOS Better Auth, pasar `AUTH_PROVIDER=better-auth`,
   `BETTER_AUTH_ISSUER`, `BETTER_AUTH_AUDIENCE` y `BETTER_AUTH_CLIENT_ID` como
   build settings de Xcode. El valor de rollback por defecto sigue siendo
   `auth0`; el callback configurado es
   `com.energyhub.universal://oauth/callback`.

## Estado de implementación

- El handler `/api/better-auth/[...all]` solo se activa si están presentes
  issuer/base URL, secreto, base dedicada y audiencia del recurso. El alta de
  usuarios y el endpoint JWT genérico están desactivados. La emisión usa
  RS256 explícito porque Better Auth usa EdDSA de forma predeterminada y el
  verificador API mantiene una allowlist fija.
- Hay pantallas de inicio de sesión y consentimiento bajo `/sign-in` y
  `/consent`. Compilan, pero todavía no se han ejercitado contra una instancia
  Better Auth con base de datos y cliente OAuth registrados.
- iOS implementa Authorization Code + PKCE S256 con `ASWebAuthenticationSession`,
  callback con validación de `state`, intercambio/renovación de tokens,
  almacenamiento Keychain `ThisDeviceOnly` y revocación best-effort del refresh
  token al cerrar sesión. `AuthProvider` conserva Auth0 para rollback y falla
  cerrado con valores desconocidos.
- Las pruebas iOS nuevas cubren validación de configuración/callback, vector
  PKCE RFC 7636, persistencia y limpieza Keychain, renovación, errores de red y
  logout con revocación simulada.
- Better Auth y OAuth Provider están fijados a `1.7.29`; PostgreSQL JS está
  fijado a `8.23.1`. El token resource se configura con RS256 y TTL de 5
  minutos para alinear la emisión con el verificador Go.
- La API conserva ambos bloques de configuración y selecciona uno por
  `AUTH_PROVIDER`, con Auth0 como valor implícito de compatibilidad cuando solo
  hay configuración Auth0 heredada.
- Falta generar/aplicar la migración Better Auth, registrar mediante un
  procedimiento administrativo el cliente iOS y enlazarlo al recurso.
- Falta configurar un issuer Better Auth local con base dedicada, registrar el
  cliente iOS público y su recurso, vincular explícitamente el nuevo `sub` a
  `energyhub-test` con rol `owner` mediante `cmd/membership`, y probar el flujo
  real en el iPhone. El árbol no tiene variables Better Auth configuradas ni se
  conectó a Railway.

## Rollback

Para volver al proveedor anterior, cambiar `AUTH_PROVIDER` a `auth0` y usar
los valores originales de `AUTH0_ISSUER` y `AUTH0_AUDIENCE`. No borrar ni
revocar la membresía original de Auth0 durante el piloto. La identidad
Better Auth debe conservar una concesión explícita propia; no se enlazan
cuentas por coincidencia de correo.

## Verificación pendiente antes de activar

- Aplicar la migración solo en la base dedicada y comprobar sus objetos.
- Probar tokens de audiencia incorrecta, vencidos, ID/session y sin token
  contra el API; se esperan 401. Un usuario autenticado sin membresía debe
  recibir 403.
- Ejecutar web, Android y backend CI en el commit final.
- Probar login, cancelación, reanudación, renovación y logout contra el issuer
  piloto en un iPhone físico; abrir `EnergyHub Pruebas → Sitios → Casa de prueba
  iOS` y comprobar el rol `owner`.
- Mantener Auth0 activo hasta que esa evidencia y el CI estén completos.
