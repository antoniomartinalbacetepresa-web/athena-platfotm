# Trazabilidad maestra inicial — 27 de noviembre de 2026

Base inspeccionada: `c60508a75e486e630905299864c546242497951e`, rama
`dev/real-market-backend`. Documento aditivo: conserva los canónicos, el contrato
horario y todo requisito histórico, incluso cuando no tenga aún una fila propia.
Incorpora las 17 áreas del contrato maestro aportado por el propietario el
27-11-2026 y las ampliaciones históricas localizadas. **Cobertura todavía parcial;
porcentaje no certificable.** No constituye aceptación operativa ni habilitación
de órdenes, conexión de cuentas, uso de credenciales reales o adquisición de datos.

## Evidencia y precedencia

Se inspeccionaron AGENTS, los cinco documentos canónicos, el registro de fuentes,
el modelo de datos, arquitectura Dashboard, ATHENA OS, inventarios MD/JSON,
registro de aceptación, auditoría XTrend y evaluación Capital.com. Se localizaron
los archivos de código/API/UI/pruebas citados y se leyeron los contratos de los
componentes principales de Market, ciclo, Radar y patrones. No se ejecutaron
pruebas nuevas en esta revisión documental. La existencia de un archivo de test
no acredita que pase; la entrega funcional y su CI exact-SHA se registran por
separado en el informe de ejecución. Los ejemplos de código son puntos de
entrada, no una auditoría de todas sus ramas ni de los miles de pruebas.

Estados usados: **En desarrollo** = componentes localizados pero flujo completo
pendiente; **Bloqueada** = necesita una dependencia externa o evidencia operativa;
**Pendiente de localizar/verificar** = esta revisión no demuestra implementación
ni ausencia. Ninguna fila de esta matriz se eleva a **Aceptada**. Los estados
históricos `implemented_ci` del JSON se conservan como afirmaciones de su SHA
original, sin trasladarlos automáticamente al HEAD actual.

Fuentes: `docs/MASTER_PROJECT.md`, `docs/ROADMAP.md`,
`docs/HOURLY_EXECUTION_2026_12_31.md`, `docs/DELIVERY_EXECUTION_2027.md`,
`docs/ACCEPTANCE_INVENTORY.md`, `docs/ACCEPTANCE_INVENTORY.json`,
`docs/ACCEPTANCE_EVIDENCE_REGISTER.md`, `docs/API_SOURCES.md`, `docs/DATA_MODEL.md`,
`docs/dashboard_v2_architecture.md`, `docs/XTREND_LITE_GAP_AUDIT.md`,
`docs/providers/CAPITAL_COM_EVALUATION.md` y contrato maestro del 27-11.
El objetivo vigente es 31-12-2026; los requisitos ajenos a la fecha del contrato
de entrega previo siguen vigentes. Los nuevos requisitos de ejecución futura no
autorizan activación real ni rebajan los controles actuales de investigación.

## Matriz por área obligatoria

Los códigos T01–T17 son referencias de esta revisión, no nuevos criterios
ponderados. Las referencias CORE/PRODUCT de esta tabla pertenecen únicamente a
`docs/ACCEPTANCE_INVENTORY.md`; los identificadores JSON se indican por separado.

| Ref. y alcance preservado | Implementación y contrato localizados | Consumidor UI / prueba localizada | Estado y aceptación que falta |
| --- | --- | --- | --- |
| T01 Market: identidad, acciones/ETF/índices/materias primas/FX/cripto, OHLCV diario/intradía, Twelve Data, 365 días, PIT, ajustes, calendario, liquidez, calidad, caché, comparadores | `backend/app/services/twelve_data_history_service.py`; `backend/app/services/persisted_market_history_service.py`; `backend/app/repositories/market_observation_repository.py`; `backend/app/api/market.py` (`/api/v1/market/history/persisted`); `backend/app/repositories/fx_rate_repository.py` | `app/lib/features/market/data/providers/athena_backend_market_data_provider.dart`; `app/lib/features/market/presentation/pages/market_page.dart`; `backend/tests/test_twelve_data_history_service.py`; `backend/tests/test_persisted_market_history_api.py`; `app/test/features/market/persisted_market_history_test.dart` | En desarrollo; datos reales bloqueados. CORE-001/006/007/008/012, PRODUCT-001/007; JSON HIST-PIT/HIST-365/HIST-CORP/DATA-LICENSE. Transporte persistido existe; calendario acreditado, fuente secundaria, derechos por activo, intradía, ajustes y cobertura real no quedan aceptados. |
| T02 News: RSS, economía/empresa/sector/macro, deduplicación, emisor, sentimiento, credibilidad, catalizadores, síntesis, alertas y trazabilidad | `backend/app/services/google_news_service.py`; `backend/app/services/recommendation_news_synthesis_service.py`; `backend/app/api/news.py` (`/api/v1/news/feed`, `/company-evidence`) | `app/lib/features/news/presentation/pages/news_page.dart`; `app/lib/features/news/services/athena_backend_news_synthesis_service.dart`; `app/test/features/news/verified_news_synthesis_acceptance_test.dart`; `backend/tests/test_recommendation_news_synthesis_cycle_api.py` | En desarrollo; CORE-014, PRODUCT-008; JSON NEWS-FEED/NEWS-SYNTH/NEWS-REAL. Faltan derechos, corroboración real y recorrido desplegado; alertas completas no auditadas. |
| T03 Investors: inversores/gestores/instituciones, posiciones publicadas, estrategias, calidad y antigüedad | `backend/app/services/sec_13f_filing_service.py`; `backend/app/services/sec_13f_information_table_service.py`; `backend/app/api/sec.py` (`institutional-filings`, `institutional-holdings/latest`, `insider-filings`); `backend/app/api/recommendation_investors_synthesis.py` | `app/lib/features/investors/presentation/pages/investors_page.dart`; `backend/tests/test_sec_13f_api.py`; `app/test/features/investors/investors_page_acceptance_test.dart` | En desarrollo; CORE-014, PRODUCT-002/026; JSON INVEST-13F. Un 13F es una divulgación retrasada, nunca ejecución en tiempo real. Faltan corroboración, derechos y aceptación transversal real. |
| T04 Núcleo ATHENA: técnico/fundamental/macro/noticias, oportunidades, anomalías, valoración/escenarios, confianza, contradicciones, abstención, ciclo idempotente | `backend/app/services/recommendation_professional_research_cycle_service.py`; `backend/app/repositories/recommendation_professional_research_cycle_repository.py`; `backend/app/api/recommendation_professional_research_cycle.py` (`research-cycle`, recuperación por hash); `backend/app/api/recommendation_latest_athena_synthesis.py` | `app/lib/features/recommendations/presentation/pages/athena_ai_page.dart`; `app/lib/features/recommendations/presentation/athena_synthesis_panel.dart`; `backend/tests/test_recommendation_professional_research_cycle_persistence.py` | En desarrollo; CORE-002/003/008/009/010/014; JSON AI-CYCLE/AI-OLLAMA/AI-REAL. Falta cadena real licenciada y evaluación prospectiva. Ollama sigue opt-in y explicativo; ninguna salida del modelo constituye autoridad de orden. |
| T05 Estrategias: técnico/fundamental, momentum, tendencia, reversión, rupturas, rebotes, RVOL, liquidez, volatilidad, noticias, scalping/intradía/horas-días/swing y combinaciones; mínimo previo de 25 sesiones | `backend/app/services/opportunity_exit_pattern_service.py`; `app/lib/features/analysis/domain/services/technical_analysis_calculator.dart`; `backend/app/api/market.py` | `app/lib/features/market/presentation/widgets/market_pattern_readiness_panel.dart`; `backend/tests/test_opportunity_exit_pattern_service.py`; `app/test/features/analysis/domain/services/technical_analysis_calculator_test.dart` | En desarrollo; CORE-004/012, PRODUCT-024. El patrón leído usa 20 sesiones previas y es descriptivo: **no demuestra** la estrategia de mínimo de 25 sesiones, reglas ejecutables/versionadas, salidas, costes ni rentabilidad OOS. La biblioteca completa de estrategias queda pendiente de descomposición y prueba. |
| T06 Radar: escaneo, movimientos/volumen/rupturas/rebotes/volatilidad/catalizadores, filtros, seguimiento, alertas y explicación | `backend/app/services/recommendation_athena_radar_service.py`; `backend/app/api/recommendation_athena_radar.py` (`athena-radar`) | Consumidor dentro del ciclo profesional; `backend/tests/test_recommendation_athena_radar.py`; `backend/tests/test_recommendation_professional_research_cycle_radar_boundary.py` | En desarrollo; CORE-004, PRODUCT-018/019; JSON RADAR. La cola de urgencia investigadora localizada no equivale a un escáner operativo completo ni a clasificación de rentabilidad. Interfaz dedicada, listas, alertas y E2E pendientes de verificar. |
| T07 Portfolio: posiciones, rentabilidad, capital/liquidez, exposición/concentración, costes/drawdown/benchmark, historial, riesgo y conciliación | `backend/app/api/user_portfolio.py`; `backend/app/api/recommendation_portfolio_event_ledger.py`; `backend/app/api/recommendation_portfolio_performance_attribution.py`; `backend/app/services/recommendation_portfolio_performance_attribution_service.py` | `app/lib/features/portfolio/presentation/pages/authenticated_portfolio_page.dart`; `app/lib/features/portfolio/presentation/widgets/authenticated_portfolio_history_panel.dart`; `backend/tests/test_user_portfolio_api.py`; `backend/tests/test_recommendation_portfolio_event_ledger_api.py` | En desarrollo; PRODUCT-003/009/022/027; JSON PORT-OWNER/PORT-FX/PORT-DEPLOY. Separar carteras simuladas/reales; los fixtures `broker_statement` no prueban conexión ni conciliación con un bróker. Faltan aceptación operativa y gestión de claves. |
| T08 Journal: decisiones, razones, señales/contexto/riesgos, resultados/errores, expectativas y auditoría | `backend/app/services/recommendation_investment_journal_service.py`; `backend/app/repositories/recommendation_investment_journal_repository.py`; `backend/app/api/recommendation_investment_journal.py` | Ciclo privado y transporte histórico; `backend/tests/test_recommendation_investment_journal_persistence.py` | En desarrollo; CORE-009; JSON JOURNAL. Revisión histórica, navegación dedicada y aprendizaje vinculado a resultados reales pendientes de aceptación. |
| T09 Devil's Advocate: objeciones, sesgos, contradicciones, escenarios adversos, insuficiencia de datos y bloqueo objetivo antes de ejecución | `backend/app/services/recommendation_devils_advocate_service.py`; `backend/app/api/recommendation_devils_advocate.py` (`devils-advocate`) | Ciclo profesional; `backend/tests/test_recommendation_devils_advocate.py` | En desarrollo; CORE-009, PRODUCT-028; JSON DEVILS. Revisión investigadora localizada; no se acredita un bloqueo determinista conectado a un motor de órdenes. |
| T10 Backtesting: simulación reproducible, OOS/walk-forward, sesgos, comisiones/spread/slippage/liquidez/latencia/financiación, estrés y benchmark | `backend/app/services/recommendation_shadow_walk_forward_service.py`; `backend/app/services/recommendation_shadow_temporal_split_service.py`; `backend/app/api/recommendation_research_forecast_evaluation.py`; `backend/app/api/recommendation_shadow_operations.py` | `backend/tests/test_recommendation_shadow_walk_forward_service.py`; `backend/tests/test_recommendation_shadow_walk_forward_macro_integration.py` | En desarrollo; CORE-005/007/011, PRODUCT-020/024; JSON LEARN-OOS. Infraestructura shadow no acredita simulador completo de órdenes ni tratamiento completo de sesgos/costes. Validación longitudinal real bloqueada. |
| T11 Aprendizaje: resultados, regímenes, degradación, calibración, falsos positivos, propuestas, versiones/promoción/rollback | `backend/app/services/recommendation_calibration_service.py`; `backend/app/services/recommendation_learning_status…5195 tokens truncated…operaciones en tiempo real ni aceptación en despliegue. Nuevas
regresiones de lectura y widget se incluyen en Chrome obligatorio.


### Hipótesis25 y Investors privado — 27/11/2026

Investors privado publicado en `98836c653d50725eebd9a4730a1dd32fad104b24`:
POST/GET autenticados comprueban propietario del ciclo antes del almacén de
síntesis; 15 regresiones focalizadas cubren dos propietarios, idempotencia,
tampering y contrato público. No se atribuye ejecución real de un modelo.

La API nueva autenticada `POST /api/v1/research/strategies/rebound25/synthetic-backtest`
solo acepta fixtures explícitos. Motor versionado separado del patrón20 existente:
cierre por debajo de los LOW de25sesiones anteriores (sin incluir señal),
confirmación POSTERIOR de rebote y entrada en apertura posterior a su disponibilidad.
Supuestos configurables, no rentabilidad aprobada: rebote >1% por defecto y espera
máxima3sesiones; stop, objetivo, tamaño, RVOL, costes y participación se suministran
explícitamente. Incluye comisiones por lado, medio spread por lado, slippage,
gaps, stop primero si OHLC ambiguo, vencimiento temporal, abstenciones y posición
abierta separada del beneficio realizado. Huellas de parámetros/entrada/resultado
permiten reproducir el artefacto. Calendario y precommit son declarados, no
atestación independiente; OOS, PIT histórico y órdenes permanecen false.

Validación cloud combinada Investors/estrategia/patrón20:82 pruebas superadas.
No equivale a estrategia completa: faltan benchmark, universo sin supervivencia,
walk-forward/OOS, integración Journal/Portfolio/Flutter y validación real autorizada.
La API no persiste precios ni conecta proveedores/brokers. CORE-004/005/007/012 y
PRODUCT-024 siguen pendientes de aceptación operacional. Recuperar SHA/CI exactos.

Cola24h: cerrar CI de creación/referencias Flutter; añadir lectura de síntesis
Investors privada y benchmark reproducible; conservar cola de derechos/cobertura
TwelveData y despliegue. No hay porcentaje global certificado ni cambio horario.


Flutter incorpora lector privado Investors sobre las rutas de98836c6: exige
cycleHash/corte, fingerprint y binding por assessment, timestamps publicación <=
disponibilidad <= generación <= corte y flags sin autoridad. Muestra resúmenes y
fuentes como salida externa no corroborada, sin confundir informes retrasados con
órdenes actuales. La vista inicia la consulta solo tras verificar el ciclo y
limpia la síntesis al cambiar cuenta/selección; error/ausencia/reintento explícitos.
Regresiones de transporte e integración de evidencias se añaden a Chrome.
Recuperar conclusión CI por SHA: no se acredita aceptación antes de superarla.


### Cierre de lotes intensivos — 27/11/2026

CI push exacta ya superada: referenciasFlutter `2bb53f3325b9b523d6170612b95d41296dec7112`
(run46059351218), Investors privado `98836c653d50725eebd9a4730a1dd32fad104b24`
(run46059440703) y estrategia `36d0d7bc5b0f29688d0726f8085a427c476a39ae`
(run46059553098). Este último:5057backend,1135Flutter,188Chrome, análisis/build/gate
superados. Los commits intermedios b113c12/96577b8 fallaron análisis estático;
las correcciones están en descendientes, no se borran sus resultados históricos.

Benchmark sintético añadido con revisión de salida1.1: buy&hold incondicional desde
primera apertura evaluable al último cierre; mismos tamaños/costes pero capital y
exposición NO normalizados. Separa realizado, valoración abierta y liquidación
terminal hipotética, incluyendo comisiones/spread/slippage y unidades-sesión.
No declara alpha, rentabilidad aceptada ni cierres ficticios.76 pruebas focales
API/estrategia/patrón20 superadas; combinado con Investors:82 superadas.

Flutter Investors refuerza flags internos/externos de scoring, corroboración y
provenance; exige corte UTC explícito y rechaza URLs con credenciales. Regresiones
incluyen estas contradicciones y presentación efectiva de síntesis Investors.
Los SHA032f3e y7af83fb y esta publicación requieren consultar su propia CI; no se
anticipa aceptación de pruebas pendientes.

Próximas24h por prioridad: comprobar HEAD yCI final; completar el recorrido contra
staging con dos cuentas cuando existan URL/secretos/variables autorizadas (losjobs
opt-in siguen skipped); unir referencias Market+News+Investors en un mismo ciclo
servidor sin permitir referencias cliente falsas; enlazar el backtest con Journal
y Portfolio simulado y evaluar walk-forward/OOS. Derechos/PIT/cobertura365 de
TwelveData, despliegue real y motor de ejecución completo siguen pendientes.
No se altera la programación horaria, main ni los cinco documentos canónicos.

### Reanudación 28/11/2026 — aceptación efímera full-stack

HEAD inicial remoto confirmado `d8aad05009b24862563b551d0472877aa5b6cdd6`, CI
push46060325621 success; checkout conserva el harness pendiente sin sobrescribir.
Regresión backend del lote previo:5064 aprobadas. Nuevas pruebas del seed:14
aprobadas. Smoke HTTP REAL en cloud, uvicorn y cliente en el mismo entorno de red:
registro/login de dos cuentas sintéticas, POST idempotente, GET propietario200,
propietario ajeno404, índice1 y bloqueo de quote vivo, todo superado.

Se añade gate obligatorio Chrome→FastAPI real en CI sobre SQLite efímera. La
semilla crea SYNTH/id1 y32 sesiones sintéticas, con secretoJWT aleatorio solo en
memoria, antes de importar repositorios globales. El harness exige directorio
nuevo y solo escucha127.0.0.1; allowlist excluye proveedores/órdenes/modelos.
El E2E usa HTTP real, creación desde formulario, reintento del mismo draft,
ausencia de acceso cruzado y recuperación posterior desde interfaz privada.
Comprueba ausencia explícita de las tres síntesis: no acredita ejecución de IA.
No usa credenciales reales ni datos externos. Su SHA/CI deberán recuperarse tras
publicación; pruebas contra staging siguen separadas, omitidas y no aceptadas.

Siguiente lote: visualización/API del backtest sintético sin inferir calendarios
reales; unión servidor de Market/News/Investors; enlace Journal/Portfolio simulado.
Licencia/PIT/cobertura365 TwelveData, OOS, despliegue y ejecución real siguen
pendientes. La programación horaria, main y los canónicos se conservan.


### Unión canónica de fuentes — 28/11/2026

El gate real730cc7a detectó una carrera de error huérfano al cambiar cuenta y
reemplazar la vista antes de suscribir FutureBuilder. f06f7a0ef686670d5d90797a1931c3be30b418cd
observa errores desde el inicio manteniendo los futures originales, los guardas
de sesión y los estados de error/reintento; añade regresión específica. Recuperar
CI exacta: no se declara superado el gate real antes de su conclusión.

El puente Market añade sourceCycleHashes opcional (máximo5SHA estrictos). Solo
lee ciclos privados canónicos del propietario autenticado con el mismo instrumento
y corte no posterior; copia evidencia News/Investors con publicación/disponibilidad,
deduplica por contenido y enlaza hashes origen en Journal. El namespace de estas
referencias es reservado al servidor, incluso con codificaciónURL/HTML/casefold.
Revalida propietario y paquete origen bajo BEGIN IMMEDIATE antes de escribir;
fallos/races no dejan artefactos destino. Sin fetch, nuevas copias de precios ni
licencias inferidas.96 regresiones focales cloud superadas (unión/histórico/news/
persistencia/procedencia externa). El cliente previo sigue funcionando sin fuentes
opcionales; falta selección de ciclos origen en Flutter para completar ese viaje.


### Laboratorio25 Flutter — 28/11/2026

f06f7a0 tiene CI push46102696060 **success**, incluido gate realChrome→FastAPI:
creación, replay idempotente, owner404 y recuperación visual. El rechazo original
de730cc7a se conserva como evidencia de la carrera corregida, no se oculta.
fa5f612 añade selección explícita de hasta5hashesNews/Investors desde el formulario;
el borrador congela/ordena fuentes y la lecturaGET exige el mismo conjunto de
referencias Journal. La validación real sigue en servidor, no en nombres cliente.

Market abre un laboratorio25 autenticado, conectado a la API estricta existente.
Usa una plantilla de40sesiones artificiales consecutivas (NO calendario real ni
preciosMarket), con brecha, confirmación y barra ambigua parastopprimero. Costes,
objetivo/stop y plazo son ilustrativos/configurables. Cliente valida identidad,
parámetros/corte, flags, formahash64, trades/PnL/costes/benchmark y límites de
comparabilidad; no declara recomputación criptográfica de fingerprints servidor.
Solicitudes congeladas, dedup, respuestas acotadas, errores/reintentos y descarte
por cuenta/dependencia. Se añaden fixturesbackend exactos, regresionescliente,
widget/navegaciónChrome y ejecución del laboratorio en el gateHTTP real.

Estas nuevas pruebasFlutter están escritas y su sintaxis revisada; deben ejecutar
CI porSHA antes deaceptación. La vía local no acreditó tests al rechazarse una
recuperación deproceso por detección demetadatos169.254.169.254; no se reintentó ni
se pidió ese acceso. Actions existente es la alternativa deejecución autorizada.
La regresiónintegral backend28-11 está ejecutándose; recuperarresultado real.

Cola24h: cerrar CI y fullstack delSHAfinal; mejorar selección/listado de fuentes
sin pegado manual; persistencia/Journal/Portfolio simulado de artefactos25;
walk-forward/OOS y datosautorizados. Derechos/PIT/cobertura365TwelveData ystaging
con doscuentas siguen pendientes. Ejecución real permanece deshabilitada. No se
modifica frecuencia horaria ni main ni los documentoscanónicos.


### Selección privada y verificación final — 28/11/2026

CI push superada de5018b1e (46102886676) yfa5f612 (46103066395). Regresión
integral backend local:5105pruebas superadas en79.62s. 8ea9d1f ejecutó1197pruebas
Flutter superadas +1skip del testfullstack reservado alstepHTTP, pero falló en
tres guardas sinbloques exigidos poranálisis; 2c5d4864314002f3fb886f0597264db4e840fc17
corrige esasguardas sin cambiarcondiciones ni desactivarcontroles. Verificar suCI.

El formulario ahora consulta explícitamente el índiceprivado del símbolo para
insertar ciclos candidatos, sin pegado manual ni fetchalabrir. No declara su
categoría/elegibilidad: el servidor sigueexigiendoNews/Investors/mismolisting y
corte. Límite5, estado carga/error/reintento, seleccióncongelada y limpieza de
candidatos al cambiarcuenta. La carga usa await/catch y generación paraevitar
respuestas tardías o erroreshuérfanos. Dos regresioneswidget nuevas cubren
selección/aislamiento y fallo/reintento sincrear ciclos.

Recuperación: partir delHEADremoto deestaentrega, comprobar susruns push y
continuar lo pendiente. No atribuir los resultadosdeunSHA aotro. Cola24h:
1)cerrarCI completa incluidolabHTTP;2)persistir artefactos25server-bound y enlazarlos
conJournal/Portfolio simulado;3)validación walk-forward/OOS y falsa señales;
4)resolver derechos/PIT/cobertura365 TwelveData y stagingautorizado. Todo incremento
sintético sigue separado deaceptación real. Motor autónomo ybrókeres conservan
alcance pero no están completados/activados. Sin cambio deprogramaciónhoraria.


Recuperación de borrador: rechazos POST400/404/409/422 se distinguen de errores de
escritura incierta. La vista permite corrección explícita conservando contexto,
exige nueva revisión humana y avisa deconsultar historial porposibles intentos
previos. No cambia automáticamente Journal ni reenvía otroborrador. Red/5xx y
fallos deverificación posterior conservan el draft congelado para replay. Se
amplían pruebas deestadosHTTP y corrección, manteniendo reintento idempotente.


### E2E combinado de fuentes — 28/11/2026

El harness efímero siembra dosciclosartificiales News/Investors para el primer
usuario futuroid1, sincrear cuentas/credenciales: exige DB/listingaislados y tablas
cuentas/ciclos/secuencia vacías. Se ejecuta después de env+app.main y antes de
uvicorn. Metadatos SYNTHETIC y URLs.invalid; no se consultanfuentes reales.
17pruebasfocales superadas, incluido registroreal id1 y aislamiento deowner2.
SmokeHTTPrealcloud superado: fuentesprivadas2, destino conNews+Investors+Market,
replay sin duplicación (índice3), acceso ajeno404 y fuentes inaccesiblesaowner2.

Chrome selecciona esasfuentes desde el formulario real, verifica incorporación,
recupera el destino por suhash (sinabriraccidentalmente unpadre) y comprueba sus
evidencias antes de ejecutar ellaboratorio25. La aceptación deesteSHA requiere
suCI exacta, no hereda resultados delSHAanterior. No implica fuentesreales,
modelos ejecutados, OOS, derechosdeuso ni aceptación endespliegue.


### Artefactos25 privados y revisión humana — 28/11/2026

Partida remota verificada10e7cb2f5ff08c814461c71b63c96a4dc916b229, CIpush
46104460030 superada. Publicados1f5dc4d (artefactos sintéticos generados en servidor,
CIpush46126642925 superada),5b7c369f (serialización ledger/purga),513beb32 (referencia
privada Journal/Radar con disponibilidad createdAt real, nunca corte artificial).
No se modifica programación horaria ni documentos canónicos ni main.

Regresión integral backend cloud:5179 superadas en82.15s. Además23 del harness
ampliado superadas; smokeHTTP real del nuevoflujo con dos cuentas artificiales:
creación/replay idéntico, lectura privada, Journal atómico/idempotente y ajeno404.
Los artefactos preservan primerhash/fecha y se recalculan al leer. Datos generados
por servidor; la API no admite precios/identidad/fechas/derechos del cliente.
El ledger ahora coordina procesos/instancias con OSlock estable y marker terminal
no financiero para impedir recreación tras cierre. Windows nativo pendiente.

Flutter incorpora guardado explícito, historial autenticado separado de posiciones
y saldo, recuperación verificable y revisión humana con hipótesis/objeción; cambios
de cuenta borran contexto y respuestas tardías. Reintento conserva draft. Añadidas
regresiones Chrome y aceptaciónHTTP de guardado→historial→revisión→Journal privado.
Pruebas Flutter escritas; no ejecutadas localmente por dependencias incompletas:
requieren CI exacta de esta entrega. No atribuirles resultados de otro SHA.

Cierre de cuenta conserva evidencia append-only según ACCOUNT_PRIVACY_LIFECYCLE,
revoca acceso y conserva aislamiento. BackupSQLite incluye tabla dinámica y
restauración revalida hash. Política legal de retención sigue pendiente.

Aceptación limitada a fixtures y controles probados, nunca a datos reales/OOS,
beneficio, broker, despliegue o sistema autónomo finalizado. TwelveData: derechos,
procedencia/cobertura365 real siguen bloqueados. Capital.com: elegibilidad España,
producto/API/contrato y derechos no acreditados; sin cuentas ni órdenes.

Cola24h recuperable: verificar CI exacta de todos los nuevos SHA; corregir fallos
sin desactivar controles; validar Windowsledger; walk-forward/OOS y comparación
normalizada; resolver licencia/PIT365TwelveData y staging autorizado. Pendiente
integrar simulaciónPortfolio con contabilidad separada, sin contaminar ledger
observado. Porcentaje global y fecha central/conservadora no certificables con
inventario actual. No hay evidencia para clasificar riesgo del31/12 como bajo.


Validación posterior del lote:513beb32 CIpush46127069309 superada.
c9fe4b7d CIpush46127373838:1231pruebasFlutter superadas,1skip deltestHTTP
reservado; análisis falló porun cast redundante enlector decreatedAt. No es una
aceptaciónChrome: lossteps posteriores no se ejecutaron en eseSHA. Corregido
cast conservando lascomprobacionesUTC. 61f28801 añadeWindows obligatorio y
56regresionesLinux superadas; suaceptación nativa se comprobará enActions.
Lifecycle/backup+harness ampliado:25pruebaslocales superadas. RecuperarSHAremoto
antes decontinuar; comprobarCI exacta deestecommit y mantener fallos históricos
visibles. No se promueve producción ni se declaran cerrados derechos/PIT/OOS.


### Recuperación paginada y estado remoto — 28/11/2026,18:40Madrid

Remoto reconsultado:b11a89b22809347035d431af56fde9c0e599f6f4, sincommits
concurrentes. SuCIpush46127624566 concluyósuccess:5188backend,1231Flutter
(+1skip reservado),284Chrome,1flujoHTTPreal y21Windows; análisis ybuildweb
superados. Los fallos previos c9fe4b7d/61f28801 siguen visibles, corregidosporb11.

Estaentrega permite recuperar artefactosanteriores a lasprimeras20/50filas:
keyset createdAtDESC/hashASC, cursorhash validado contraelmismoowner ysin
leer contenido ajeno; empates deterministas e inserciones posteriores sin
desplazar páginas antiguas. Flutter carga más explícitamente, conserva lista y
cursor tras error, detecta duplicados/desorden y descarta respuestas tras cambio
de sesión. ChromeHTTP crea21variantes artificiales y recupera eloriginal mediante
segundapágina. Focalbackend46pruebas superadas; Flutter yHTTP ampliados pendientes
deCI exacta deesteSHA. No implica acceso a datos reales niOOS.

Automatización6ab7c11117d48191b26de6f99fff96ae reconsultada: enabled,hourly,
selecciónentorno inherited,environmentsnull. Últimoresultado delrun
 dbded475-53cc-8331-bef3-dce26e62b47e declara0commits/0pruebas, coherenteconHEAD
sinavance durante lapausa. Noacredita ejecutor ni errores deconexión concretos:
no invocóGitHub. LaAPIupdate expuesta noadmite environmentId/environmentConfigId,
porloque novinculamos elcloud desdeesta herramienta. Requiere capacidad de
plataforma para adjuntar configuracióncloud aesa tarea yunaejecuciónprogramada
real posterior quepublique. Nocambiamos prompt,frecuencia ni creamosschedules.

Continuidad24h: verificarCI exacta/recuperación21artefactos; resolver vinculaciónde
ejecutor enplataforma; validarOOS/walkforward yPortfolio simulado separado;
derechos,retención yPIT365TwelveData; stagingautorizado. Mantener todoslos IDs
delcanónico pendientes deaceptaciónoperativa. Riesgo31/12alto mientras noexistan
cobertura/rights reales, despliegue ycadencia autónoma acreditada; fecha central
yconservadora noestimables conrigor porinventarioparcial ydependenciasexternas.


Corrección de integración de tests de paginación:1f26aca publicó código y46
regresionesbackend superadas; runpush46171661576 detectó4errores decompilación
porusar AuthSession.forTesting conparámetro nombrado envez delposicional vigente.
Se corrigen ambas llamadas sinmodificar AuthSession ni desactivarpruebas. La
validaciónWindows delmismo workflow se amplía a artefactos, paginación ybackup,
además deledger/cierre. Resultado nativo deestaampliación pendiente delSHAfinal.


Windows ampliado01f54d3/run46171947859 encontró defecto real previo:backup
abría staging rb yfsync/_commit fallabaEBADF(66passed/1failed). Reproducido en
Linux mediante regresión que exige descriptor escribible sin cambiarbytes:
1falló/2pasaron antesdelarreglo. Se abre sólo lapareja stagingpropia r+b,
conservando fuente readonly, fsyncobligatorio, publicaciónexclusiva yrollback.
Se añaden pruebasde falloenprimero/segundoflush sinpublicar parincompleto y
se mantienen enWindows obligatorio. No seomiteelcontrol deflush alfallar.


Restauración durable: inspección posterior encontró que restorepublicaba elnuevo
nombre sinflush explícito delstaging nidel directorio. Tresregresiones fallaron
antes delcambio (3fallos/3pasadas). Ahora verifica esquema, sincronizastaging
escribible, publica sin sobrescritura ysincroniza directorioPOSIX; antefallo,
retira únicamente su propio destino yconserva reemplazo concurrente observado.
70regresionesbackup/restore/cicloverificado superadas encloudLinux después.
Windows sigue sin APIportable dedirectoryfsync: no seafirma garantía universal
antepérdida dealimentación ni aceptaciónoperativa endispositivo delpropietario.
Se mantienen las6regresiones de flush/publicación enCI Windows obligatoria.


PrivacidadbackupPOSIX: dosregresiones conumask0 reprodujeron que backup,
manifiesto yrestauración heredaban permisos legibles porotrosusuarios. Ahora
sólo losarchivos stagingpropios se restringen a0600 antesdel flush/publicación;
la fuente conserva suspermisos. Permisos/backup/restore:72pruebas focalizadas
superadas. WindowsACL esuncontrato distinto, pendiente devalidaciónoperativa.

CI0978c81 encontró1fallo/5200pasadas: stub deerror delalmacénsecundario asumía
quesólo existiría unfsync dedirectorio; ahoraelrestore drill legítimamenteañade
el suyo. Elstub inyectaelfallo específicamente enpublicaciónsecundaria, permite
fsync real deldrill yexigeque sealcance eldestino. Se conserva rollback yla
aserción original deque noquede parincompleto. No sereduce ningúngate.


Regresiónintegral cloud posterior alajuste destub/permisos principales:
5203superadas en88.73s. Seamplía elmismo control deprivacidad alcopiado
secundario: una regresiónadicional falló antesdelcambio (permiso0666 conumask0).
El opener exclusivo ahora crea ambosarchivos con0600 antesdecopiar bytes;
conserva rechazo depreexistentes/symlinks,verificación,drill yfsync obligatorio.
Esta últimaampliación sevalida focalmente yrequiereCI integral delSHA publicado.


Concurrencia copia secundaria: tresregresiones reprodujeron que rollback borraba
unarchivo sustituido porotrowriter antesdelfallo depublicación(3fallos/13pasadas).
Ahora conserva identidad device/inode deldescriptor creado yantesdelimpieza
compara lstat, evitando borrar reemplazos observados o symlinks ajenos. No afirma
atomicidadfrente aescritores externos quenorespeten elprotocolo entrelstat/unlink.
Pruebas secundarias completas se incorporan aWindows obligatorio, incluyendola
apertura exclusiva yprotección de reemplazos. No cambialaprogramación horaria.


### Riesgo monetario de cierres sintéticos — 28/11/2026

Partida remota9548e8107f5db9dc17784961e902f9cb5ee185b5, CIpush46173240478
superada:5207backend,1239Flutter,292Chrome,1HTTP y89Windows. Canónicos/AGENTS,
main yprogramación horaria conservados. CORE012/PRODUCT024 siguen pendientes de
aceptación real/OOS, sin porcentajes nuevos.

Se añade GET privado artifacts/{hash}/closed-trade-risk desdeartefacto validado
yrecalculado, sincliente-precios ninuevasfilas. Drawdownmonetario porcierres
netos tras costes, pico inicial0, ganancias/pérdidas agregadas, PF/winrate nulos
cuando nohay denominador. Excluye abiertos/intradiario/capitalnormalizado: noes
riesgo total decartera, rentabilidad ajustada ovalidación OOS. Guarda identidad y
huella delresultado original; no modificaelartefacto ni suhash. availableAt es
la disponibilidad delINPUT; reportGeneratedAt eselcálculo actual, sinretrofechar.

Flutter verificavínculo,cuentas,aritmética,flags yfechas; consulta explícita con
carga/error/retry. Cambio desesión odetalle descarta respuestas tardías incluso
alrecargar mismoartefacto. E2E Chrome añadeconsulta real yotroowner404. Backend
96regresionesfocales superadas,22 nuevas deestadística/overflow/identidad/PIT/
autenticación/tamper. Pruebas Flutter escritas, pendientes deCI deesteSHA;
noejecución local porcacheincompleta. Windows incorporaelcontrato nuevo.

Automatizaciónúltimorun274e2bc8-b4d8-8333-ad35-044549a04e78 de20:04Madrid:
informa0commits/0pruebas, sinhaber invocadooperacionesGitHub peseadescubrirlas.
No permiteinferir permiso ausente niconexión efectiva deejecutor. LaAPIexpuesta
sigue sincampo paraadjuntar environmentConfigId ala tarea existente: autonomía
productiva noacreditada. Sin cambiosdeprompt/schedule/duplicados.

Cola24h: comprobarCI exacta; comparar diagnósticos deconfiguracionesguardadas
sinranking/promoción ni falsoalpha; OOS/walkforward reproducible; contabilidad
Portfolio simulado separada; evidencia derechos/PIT365TwelveData ystaging.
Capital.com sincuenta niaccionesreales/contratoEspaña verificados. Ejecuciónreal
deshabilitada; alcance motorautónomo/IBKR conservado, no declaradofinalizado.


### Comparación privada de configuraciones guardadas — 28/11/2026

Desde7394ad67 seañade comparación explícita de dosartefactos propios leídos en
unúnico snapshotSQLite. Rechaza mismoartefacto,otropropietario yseries/fechas/
inputFingerprintincompatibles; sin nuevasfilas ni alteración dehashes. Expone
cambiosdeparámetros/deltas monetarios ysi costes/unidades sondiferentes, nunca
ganador nialpha nicapital/exposicióncomparable. Noes selecciónautomática.

Flutter recupera protocolo inmutable validado yverifica loscambios exactos y
supuestos contraambasconfiguraciones. Muestra valoresizquierda→derecha yavisos.
Selección sólo delíndiceprivado,paginaciónexistente,GETverificado antescomparar,
retry yguardas trasreload/cambio deowner. Parsea flagsnested yseparafuente vs
reporteactual. Rechaza cortes dedatos distintos yrelacionesnuméricas inválidas
con comparaciónnormalizada sinoverflow de tolerancia. ChromeHTTP selecciona
variantecon comisión2 frentea1 yverifica aviso yownerajeno404.

Backend109regresionesfocales superadas,11nuevascomparación y2delharness.
SmokeHTTPrealcloud superado:deltaPnL -0.01930309699999988USD ydeltaDrawdown
+0.01930309699999988USD entreDOSfixtures,ajeno404,mismo400,índice2sin nuevasfilas.
Es comprobaciónaritmética sintética,nounresultadobursátil.Las nuevaspruebasFlutter
siguenpendientes deCI exacta. Windows incluyecomparación, sinbroker/órdenes/datos
reales. CORE012/PRODUCT024/PRODUCT020 noseelevan aaceptaciónoperativa.

Cola24h recuperable: CIexacta de amboslotes; OOS/walkforward con parámetros
predeclarados; límites deterministas ycontabilidadsimulada separada; derechos/
PIT/cobertura365TwelveData ystaging. Pendientevinculaciónreal delejecutor horario;
elprompt noacredita conexión. Sinprevisióncentral/conservadora certificable,
riesgo31/12alto yporcentajeglobal nocertificable. Manteneralcancecompleto.


### Twelve Data 429 y regresiones de recuperación — 28/11/2026

Desde 5d827806, el adaptador existente añade excepción tipada compatible y
cooldown monotónico por instancia, HTTP 429/JSON 429, Retry-After en segundos o
fecha y estado protegido entre hilos. Durante la espera no emite HTTP, no
reintenta ni duerme y no conserva precios en caché. El hint se acota a 3600;
un bloqueo de 7200 segundos no permite HTTP prematuro. Los valores gigantes se
acotan sin conversión int costosa. Validador OHLCV y PIT false sin modificaciones.
203 regresiones focalizadas locales superadas, incluidas 27 nuevas y la cobertura
histórica/PIT. Documentación oficial consultada en la política Twelve Data; no
acredita cuenta ni licencias. Windows añade el cooldown a la selección obligatoria;
todas estas respuestas HTTP son sintéticas.

Se amplía la aceptación Flutter con una regresión de recarga inmediata del mismo
artefacto sin frame intermedio: selección y resultado anteriores deben borrarse y
el botón quedar inhabilitado. El SDK ya tiene didUpdateWidget que sincroniza
initialValue; no se cambió producción ni se afirma un bug resuelto. La ejecución
del test queda pendiente de CI, sin ejecución local Flutter.

Recuperar HEAD remoto antes del siguiente lote. Consultar CI exacta en Actions;
no heredar verde de 7394ad67 sin consultar 5d827806 y esta entrega. Cola de 24h y
bloqueos anteriores intactos. El inventario parcial sigue siendo la referencia de
aceptación: porcentaje no certificable y fechas central/conservadora sin base
suficiente. Sin servicios contratados, brókeres, cuentas reales ni cambios en la
automatización horaria.


### Contratos walk-forward y cronología de etiquetas — 28/11/2026

Base remota verificada: 74a2d86aaa2004008acebcd7e15d31326ab4729c.
Tres correcciones integradas en los servicios existentes: parámetros enteros
estrictos sin coerción de booleanos/decimales; recuentos coherentes con datasets
y folds evaluados; cronología consciente de zona horaria y madurez de etiquetas.
Se rechazan planes futuros, repetidos o regresivos antes del evaluador. Los folds
expansivos pueden solaparse: esto no demuestra independencia estadística ni
rentabilidad fuera de muestra. La selección temporal no depende de resultados.

Regresión conjunta cloud: 657 pruebas superadas. Suite integral y CI del SHA
de publicación pendientes en el momento de escribir este checkpoint; consultar
Actions para el SHA exacto, sin heredar el verde anterior. Regresiones nuevas
son sintéticas, sin datos adquiridos ni órdenes. No se eleva ninguna capacidad
a aceptación operativa. Contratos externos y Flutter sin cambios.

Siguiente lote: validar el contrato directo del dataset de calibración antes de
acceder a SQLite; después revisar la evaluación multihorizonte con los mismos
criterios. Persisten derechos/PIT/365 días de Twelve Data, evidencia OOS real,
aceptación de despliegue y ejecución programada productiva como bloqueos.
Inventario parcial: porcentaje y previsiones central/conservadora no certificables;
riesgo del 31/12 alto. Automatización horaria y alcance histórico conservados.


### Entrada directa de calibración y multihorizonte — 29/11/2026 Madrid

Entrega anterior: bed35c49ee2eaf17cecb7828992125f4ff6d35f2, push Actions
46199454405. Backend integral cloud de ese lote: 5409 superadas (79,95 s).
Segunda entrega: horizonte entero positivo y benchmark booleano antes de acceder
a SQLite; as_of válido antes de persistencia; mínimo y horizontes multihorizonte
exactos, sin truncar decimales ni aceptar booleanos o conjuntos sin orden.
Listas y tuplas ordenadas válidas conservadas; evidencia ausente sigue sin
imputarse como éxito y productionEligible permanece false.

Regresiones antes de corregir: calibración 8 fallidas/4 superadas; multihorizonte
8 fallidas/9 superadas. Después: 686 regresiones conjuntas cloud superadas,
incluidas las 29 nuevas de estas dos entradas. No es prueba de rentabilidad,
ni aceptación de modelos, ni ejecución de inversión autónoma. Consultar Actions
por SHA exacto de esta entrega para la integral posterior. Flutter sin cambios.

Automatización consultada: ejecución programada 24bf8faf-6c24-832e-abae-fecd3ed2ae48
del 28/11 a las 23:01 Madrid declara 0 commits/0 pruebas; reconoció herramientas
pero no invocó repositorio. No hay evidencia de rechazo de permisos. Selección
de entorno heredada con detalles no disponibles: no acredita ejecutor conectado.
Frecuencia, prompt y programación conservados; autonomía productiva no resuelta.

Cola 24h: verificar CI de ambos SHA; validar contratos de folds en acceso directo
al evaluador; completar evaluación OOS con evidencia autorizada y parámetros
predeclarados; límites/contabilidad simulada separados del capital real. Persisten
licencia/PIT/365 días, compatibilidad contractual de Capital.com, staging y
ejecutor horario como dependencias. Sin cambio del inventario de aceptación
operativa, sin porcentaje global ni fecha de finalización certificables.
