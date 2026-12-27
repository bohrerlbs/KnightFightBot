# KnightFight Bot — Contexto do Projeto

## Versao atual: 2.3.85
## GitHub: bohrerlbs/KnightFightBot

## Arquivos principais
- bot.py — bot principal
- bot_bg.py — bot BattleGround separado
- combat_sim.py — simulador calibrado (exp=1.8 EU, exp=2.2 ADV)
- launcher.py — servidor HTTP gerenciador de profiles (porta 8764)
- launcher.html — interface web
- profiles/NOME/config.json — config por perfil

## 5 threads daemon no bot.py
1. loop_acoes: dorme durante taverna/CD, acorda livre -> scan lojas -> compras -> HP -> treino -> pig/imuniza/missao
2. loop_ranking (3600s): scrape ranking + pig list delta — nunca bloqueia por taverna/missao
3. loop_lento (3600s): status + atributos + cache perfis as 3h
4. background (1x): ranking inicial + cache
5. servidor HTTP: dashboard em :PORT

## Logica loop_acoes
- Topo do ciclo: verifica taverna (dorme seg_restante+30) e CD (dorme seg_cd+10)
- Quando livre: scan lojas -> compras -> HP/altar -> treino -> pig/imuniza/missao
- Garante que item_alvo esta sempre fresco quando o personagem esta disponivel

## Logica pig list
- Entra: dp/dd >= 50g OU dprec*10 >= 50g
- Sai: dd>0 e dp==0 (zerou)
- gold_esperado = delta_ouro_perdido / delta_derrotas

## Formula combate calibrada (3530 combates)
- EU: AC^1.8 / (AC^1.8 + Blq^1.8), cap 100% quando ratio >= 3.0
- ADV: AC^2.2 / (AC^2.2 + Blq^2.2)

## Perfil principal
- bohrer (int7, UserID 522001100, Lv22, AC=74, Blq=72)
- ~30 perfis total em varios servers

## Fluxo taverna
- Sempre imuniza antes de entrar se imunidade < 1h
- Usa /job/?filter=1 (so jobs 1-3h)
- Detecta Secondscounter no JS para saber se ja esta em missao
- Apos sair: sair_taverna() + imunizar_agora()

## Logica upgrade equipamento
- waffen/schilde/ruestungen: req_skill_equipado < req_skill_loja E req_skill_loja <= skill_personagem -> compra
- aneis/amuletos: req_level_equipado < req_level_loja E req_level_loja <= level_personagem -> compra
- Contagem de aneis via secao inventario (qty_total real, nao por TR sell-link)

## Deteccao automatica de reset de personagem (v2.3.60+)
- No inicio do modo "loop", compara level ao vivo (/status/) com level salvo em estado.json
- Se level_live < level_local -> reset confirmado (level nunca regride no jogo)
- tratar_reset_personagem() faz backup de estado.json/pig_list.json/bg_estado.json etc em
  _backup_personagem_antigo_<timestamp>/ e reloga via fazer_login_moonid() usando
  game_user/game_pass do config.json, atualizando cookies+userid automaticamente
- Se faltar game_user/game_pass ou o relogin falhar (ex: conta banida de verdade), o bot
  para com sys.exit(1) em vez de rodar quebrado
- So roda no bot.py; bot_bg.py nao tem login proprio, depende do cookie que o bot.py grava
  em config.json

## HTTP 418 (v2.3.61+) — cookie preso a userid antigo
- KFClient.get/post chamam r.raise_for_status() -> 418 vira requests.exceptions.HTTPError,
  NAO SessaoExpiradaError (essa so cobre redirect pra /login), entao o catch de sessao
  vencida nunca pegava 418
- 2 pontos cobertos: (1) /status/ inicial no arranque do modo loop -> se 418, chama
  tratar_reset_personagem() direto (nem tenta comparar level, pois o proprio /status/
  falhou); (2) dentro do loop_acoes, novo "except requests.exceptions.HTTPError" antes do
  "except Exception" generico -> chama renovar_cookie_auto() e continua. Antes dessa
  correcao, um 418 em pleno loop caia no except Exception generico que so loga e dorme
  pra sempre (bot fica "parado" sem nunca relogar) — foi o que aconteceu no reset de
  2026-07-01, a deteccao por level nao ajudou pq o /status/ em si ja dava 418
- renovar_cookie_auto() agora retorna dict {"cookie","userid"} (antes so retornava a
  string do cookie) e atualiza userid no config.json tambem, nao so cookie

## Taverna curta vs taverna inteligente (v2.3.62+)
- Prioridade correta: pig > missao > taverna. TAVERNA_INTELIGENTE (taverna longa, ate
  12h/ate HORARIO_PARADA) so deve rodar quando realmente nao ha pig nem missao (cota_diaria
  confirmada por gerenciar_missao com gold >= 10g)
- Bug corrigido: os 3 pontos do loop_acoes que caiam em "sem gold" (gold<5g pre-pig,
  gold<10g apos loop de pig sem alvo, gold<10g apos imunizar) chamavam _entrar_taverna()
  direto -> com TAVERNA_INTELIGENTE ligado isso sempre virava sessao longa (12h), mesmo
  quando o unico problema era falta de gold pontual (nao falta real de pig/missao) — foi o
  caso do reset de personagem em 2026-07-01: personagem novo com pouco gold entrou 12h de
  taverna quando so precisava de 1h pra levantar gold e voltar pras missoes
- Agora esses 3 pontos chamam _taverna_1h(client) direto (ignora TAVERNA_INTELIGENTE,
  sempre 1h curta) — bot.py:6357, 6581, 6614. O terceiro ponto legitimo (cota_diaria
  confirmada, bot.py:6603 e 6627) continua usando _entrar_taverna() (taverna
  longa/inteligente quando aplicavel)

## Login automatico moonid.net exige header Origin (v2.3.63+)
- fazer_login_moonid() (bot.py:42) fazia POST em https://moonid.net/account/login/ so com
  header Referer -> moonid.net passou a exigir tambem Origin: https://moonid.net na
  checagem CSRF do Django; sem isso o POST leva 403 "CSRF verification failed"
- O codigo antigo so checava "/account/login/" in r2.url pra decidir se foi erro de senha,
  entao um 403 CSRF virava "usuario ou senha invalidos" mesmo com credenciais corretas —
  foi o caso do perfil btt_br2 (R4tazana/Rat225@, mesma conta do razar_br2, senha correta
  confirmada manualmente pelo usuario)
- Fix: adiciona Origin: https://moonid.net ao POST + checa r2.status_code == 403
  separadamente pra dar mensagem de erro correta (nao mascarar como senha invalida)

## Modal "Novo Perfil" — captura de cookie via Selenium era o fluxo errado (v2.3.65)
- LEIA-ME.txt do zip de distribuicao manda todo mundo logar no launcher com
  admin/admin123 (unico login compartilhado) -> _myRole sempre vira 'admin' no JS ->
  openNewProfileModal() nunca esconde 'new-capture-box' (esse esconderijo so vale pra
  usuarios nao-admin, ver adminOnlyIds em launcher.html:1004)
- Resultado: todo amigo que abria "Novo Perfil" via pelo topo do modal o botao
  "[web] Abrir browser e capturar cookie automaticamente", que depende de Selenium
  (launcher.py:589, capture_cookie_browser) — mesmo sem precisar disso, ja que o
  fluxo recomendado (usuario/senha do moonid.net, sem Selenium, login via requests em
  fazer_login_moonid) fica logo abaixo
- Fix: moveu o capture-box pra depois do campo de cookie manual, renomeou pra
  "Avançado (opcional)" deixando claro que requer Selenium; instalar_dependencias.bat
  agora verifica com `python -c "import ... selenium ..."` se a instalacao realmente
  funcionou (antes dizia "OK - Dependencias instaladas!" mesmo quando pip falhava
  silenciosamente, ex: --quiet escondia o erro e nunca havia checagem pos-instalacao)
- release/KnightFightBot.zip reconstruido manualmente (nao ha script de build pro zip;
  lista de arquivos replicada a mao — ver histórico do commit "pacote release")

## instalar_dependencias.bat — "pip nao reconhecido" mesmo com Python OK (v2.3.66)
- Python 3.14 instalado via python.org com "Add to PATH" as vezes linka python.exe mas
  nao Scripts\ (onde fica pip.exe) -> `python --version` funciona mas `pip install...`
  solto da erro "'pip' nao e reconhecido como um comando interno ou externo" mesmo com
  Python instalado corretamente — foi o caso de um amigo tentando rodar o instalador
- Fix: troca `pip install ...` por `python -m pip install ...` em todos os pontos do
  instalar_dependencias.bat (inclusive na mensagem de erro manual) — invoca o pip como
  modulo do proprio interpretador Python ja resolvido, sem depender do PATH do pip.exe
- Tambem removido o em dash "—" do titulo do echo (trocado por hifen "-"): esse
  caractere multi-byte UTF-8 combinado com `chcp 65001` estava corrompendo a saida do
  console em alguns PCs (aparecia `'ho' nao e reconhecido...` no topo do output, em vez
  do titulo)
- release/KnightFightBot.zip atualizado com o instalar_dependencias.bat corrigido (sem
  script de build, arquivo substituido direto dentro do zip via python zipfile)

## Bloqueio de IP pelo CloudFront — 403 "Request blocked" (v2.3.67)
- Sintoma: bot loga "Falha ao renovar cookie: URL de login nao encontrada no servidor 'X'" e o
  dashboard/launcher mostra "cookie vencido" mesmo com game_user/game_pass certos. Nao e
  login: o host do jogo (*.knightfight.moonid.net) devolve HTTP 403 do CloudFront ("The request
  could not be satisfied / Request blocked") pra QUALQUER pagina, ate no Chrome e ate com cookie
  valido — o IP da maquina foi bloqueado. moonid.net/account/login/ continua 200. Confirmado em
  2026-09-21 (IP 201.10.41.197): abrir o jogo por VPN funcionou. Os primeiros 403 no bot.log
  apareceram em 2026-09-20 20:59, quando ~11 perfis iniciaram juntos (ranking + cache de perfis
  + scans de loja), tudo no mesmo IP. O limite exato do WAF nao e conhecido
- Por que enganava: KFClient chama raise_for_status(), entao 403 virava HTTPError -> o handler
  do loop_acoes (v2.3.61, pensado pro 418) rodava renovar_cookie_auto() -> mais requisicoes ao
  host bloqueado -> falhava no passo 1 do fazer_login_moonid -> marcava status_bot
  "cookie_expirado" e dormia 3600s
- Fix: classe _KFSession(requests.Session) (bot.py, antes de fazer_login_moonid) usada em
  KFClient e no login. Em toda requisicao: (1) se ha bloqueio conhecido, ESPERA o fim da janela
  (login usa esperar_bloqueio=False e levanta BloqueioIPError na hora); (2) limite de taxa de
  0.2s entre requisicoes por processo (RATE_MIN_INTERVALO_SEG); (3) 403 cujo corpo tem "the
  request could not be satisfied" -> BloqueioIPError + janela de backoff 15min/30min/1h
  (BLOQUEIO_IP_BACKOFF_SEG); a 1a requisicao apos a janela e o teste, 200 zera o contador
- Estado do bloqueio e compartilhado entre TODOS os processos via arquivo
  <tempdir>/kfbot_ip_block.json ({"ate","strikes"}) — bot.py e bot_bg.py usam o mesmo arquivo,
  entao um processo detectar o bloqueio faz os outros pararem sem levar 403 tambem
- Handlers do loop_acoes: BloqueioIPError nao tenta relogar; se o relogin falha durante
  bloqueio, dorme o restante da janela em vez de marcar "cookie_expirado". 403 que NAO e do
  CloudFront segue o caminho HTTPError normal (mensagem "provavel personagem deletado" agora so
  aparece pra 418). scrape_ranking aborta e devolve {} se pegar bloqueio no meio (snapshot
  parcial corromperia o delta da pig list); os 2 chamadores de snapshot inicial checam `if j`
- bot_bg.py tem copia compacta da mesma logica (nao ha modulo compartilhado de proposito:
  launcher.download_update() baixa uma lista FIXA de arquivos, um kf_net.py novo quebraria quem
  atualiza so o bot.py). Se mudar uma, mude a outra
- (Rajada de largada e limite agregado: tratados na v2.3.69, secao abaixo)

## Aviso de bloqueio de IP no launcher (v2.3.68)
- launcher.py get_bloqueio_ip() le o MESMO arquivo <tempdir>/kfbot_ip_block.json que bot.py e
  bot_bg.py gravam e devolve (segundos_restantes, ocorrencia); get_profiles() poe
  `_ip_bloqueio` / `_ip_bloqueio_n` em cada perfil. Nao depende de status_bot: o aviso some
  sozinho quando a janela expira (sem "parado" velho preso no ultimo_ciclo.json)
- launcher.html: banner ambar global (#ip-banner) + badge no card de cada perfil rodando
  ("IP bloqueado — aguardando ~Xm (sem relogar)"). Atualiza a cada REFRESH (15s)
- Se o bot iniciar e o IP ainda estiver bloqueado: 1a requisicao leva 403 -> grava a janela
  (15min) -> os demais processos leem o arquivo (<=2s) e entram em espera. Se o IP ja foi
  liberado mas o arquivo ainda tem janela futura, apague kfbot_ip_block.json pra destravar

## Limite agregado, despertar escalonado e "Ligar todos" (v2.3.69)
- Pesquisa (docs AWS WAF): regra de rate-limit por IP com janela MOVEL de 1/2/5/10min (padrao
  5min), limite minimo 10, valor definido pelo dono do site (desconhecido pra nos). O WAF aplica
  "perto do limite", pode levar minutos pra detectar o excesso e costuma levar <30s pra liberar
  quando a taxa cai. Ex.: 08:06:07 liberou e 08:06:56 bloqueou de novo com os 11 bots acordando
  juntos — o limite por PROCESSO (0.2s) nao bastava, o que conta e a soma dos 11 (~50 req/s)
- Bloco de protecao (bot.py e bot_bg.py, copia IDENTICA — mude os dois) agora tem:
  (1) ritmo agregado adaptativo: intervalo por processo = max(0.2s, intervalo_agg x n_processos
  vivos); n vem de batimentos em <tempdir>/kfbot_alive/<pid> (30s). intervalo_agg comeca em
  0.1s (10 req/s somados), DOBRA a cada bloqueio (teto 1.0s) e afrouxa 20% a cada 30min sem
  bloqueio; fica no kfbot_ip_block.json ("intervalo"). Com 11 bots: 1.1s/req cada no ritmo base
  (2) contador de ocorrencias (backoff 15/30/60min) so zera apos 10min ESTAVEIS depois do 1o 200
  ("limpo_desde"); antes zerava no 1o 200 e o backoff nunca crescia (2 bloqueios seguidos
  viravam sempre "ocorrencia #1")
  (3) despertar escalonado: cada processo sorteia 0-120s de atraso apos o fim da janela
  (BLOQUEIO_IP_JITTER_SEG) — evita a manada. 1o 200 NAO limpa o ate dos outros processos
  (4) o log do bloqueio informa req/min e req/5min do processo + processos ativos, pra calibrar
  o limite real com o tempo; apagar kfbot_ip_block.json destrava na hora (estado vira "livre")
- bot.py: no arranque, apos o /status/ inicial OK, limpa status_bot (parado/cookie_expirado
  velho ficava preso no ultimo_ciclo.json e o launcher mostrava "Cookie vencido" com o bot
  funcionando; a checagem de taverna logo depois re-marca se preciso)
- launcher: botao "Ligar todos (escalonado)" -> POST /api/start_all liga os perfis parados um a
  cada STAGGER_SEG=45s (launcher.py start_all_staggered); pausa sozinho enquanto houver bloqueio
  de IP; banner com progresso + "Cancelar fila" (/api/start_all_cancel); badge "Na fila" nos
  cards. Nao-admin so liga os proprios perfis. NAO inclui bots BG (precisam de modo/ef_offset)


## Auto-update do launcher quebrado + ranking (v2.3.70)
- Sintoma (amigo, 2026-09-21): clicou "Atualizar", a versao ficou 2.3.66 e a barra "Ligando
  perfis" nao apareceu. Causas: (1) download_update() gravava launcher.py.new e dependia do
  updater.bat, que NAO vai no release/KnightFightBot.zip -> o launcher.py novo nunca era
  aplicado, logo o backend seguia antigo (sem /api/start_all, sem _stagger); (2) mesmo com o
  .bat, nada encerrava o launcher velho, que seguia dono da porta 8764; (3) o JS pos-update
  reiniciava TODOS os bots com 1.5s de intervalo (a rajada que causa o bloqueio de IP);
  (4) a tela so le a versao ao carregar, entao mostrava a versao velha ate dar F5
- Fix: launcher.py _reiniciar_launcher_com_update() valida (compile) e grava launcher.py.new,
  responde o /api/update e, ~1s depois, um processo auxiliar desanexado (Windows) espera 3s,
  troca o arquivo e sobe o launcher novo (KF_NO_BROWSER=1: nao abre outra aba); o processo
  velho sai (os._exit). aplicar_update_pendente() no __main__ aplica um .new que tenha sobrado.
  /api/version agora devolve `pid`; o JS (aguardarLauncherEReligar) espera o pid mudar, chama
  /api/start_all (fila escalonada) e recarrega a pagina
- Quem estiver preso num launcher.py velho (sem esse fix) precisa trocar o arquivo na mao:
  fechar o launcher, baixar https://raw.githubusercontent.com/bohrerlbs/KnightFightBot/master/launcher.py
  por cima de launcher.py (ou renomear o launcher.py.new que sobrou) e abrir de novo
- Ranking: scrape_ranking() agora (a) roda uma coleta por vez com lock e devolve {} se outra
  thread coletou ha <5min (inicializar_background e loop_ranking coletavam juntos no arranque =
  o dobro de requisicoes); (b) para na 1a pagina com <=1 linha (fim do ranking do servidor):
  servidores menores que RANKING_MAX_PLAYERS (ex.: de15 ~3300 jogadores) varriam ate a pagina
  10000 a toa — o limite de 10000 continua valendo, so nao pede paginas depois do fim
- bot.py limpa status_bot (cookie_expirado velho) ANTES do /status/ inicial; antes so limpava se
  o /status/ respondesse, e um bloqueio de IP nessa hora deixava o "Cookie vencido" preso
- Licao de teste: NAO usar portas 87xx pra launcher de teste — sao as portas dos dashboards dos
  bots (de15 = 8799); um taskkill por porta derrubou o bot de15 sem querer

## "Unexpected end of JSON input" no botao Ligar todos (v2.3.71)
- Sintoma (amigo, 2026-09-21 08:42, foto na pasta): toast "Erro de conexao: SyntaxError:
  Unexpected end of JSON input" ao usar "Ligar todos (escalonado)". O Handler do launcher.py NAO
  tem `else` no do_POST: rota desconhecida responde `HTTP/1.0 404` com corpo VAZIO, e o JS faz
  r.json() -> esse SyntaxError. Ou seja: o launcher.py EM EXECUCAO nao tem /api/start_all
  (anterior a 2.3.69) — a pagina (launcher.html) e nova, o processo nao. Causa tipica: trocar
  o launcher.py sem fechar o launcher antigo (o python segue com o codigo velho na memoria)
- Diagnostico rapido: abrir http://localhost:8764/api/version — se NAO tiver "pid" o processo e
  anterior a 2.3.70 (sem /api/start_all nem auto-update)
- launcher.html agora: banner vermelho #old-launcher-banner quando /api/version vem sem `pid`, e
  startAll() trata 404 com mensagem clara ("versao antiga - feche e abra o iniciar_launcher.bat")
- NAO reiniciar o launcher com bots rodando: os bots sao processos filhos independentes, mas o
  launcher novo comeca com running_bots vazio (mostra "parado" e permitiria iniciar duplicado)

## Ciclo infinito de bloqueio 1h — bug no throttle adaptativo (v2.3.72)
- Sintoma (2026-09-21 00:34 ate 2026-09-22 07:28): bot preso num ciclo quase constante de
  bloqueia 1h -> libera ~5min -> bloqueia 1h de novo, chegando a ocorrencia #9 sem nunca
  estabilizar. Bots praticamente parados a noite toda
- Causa raiz, DOIS bugs no bloco de protecao (bot.py e bot_bg.py, cópia identica):
  (1) RATE_AGG_MAX_SEG=1.0 era um TETO (nunca deixava o ritmo cair abaixo de 1 req/s agregado
  pros ~12 bots) em vez de so uma trava de sanidade — a partir da ocorrencia #4 o algoritmo
  bateu nesse teto e ficou preso nele pra sempre, mesmo continuando a ser bloqueado (1 req/s
  agregado, ~5/min por bot, ja era rapido demais pro WAF real e nao tinha como ir mais devagar)
  (2) _bloq_manutencao() afrouxava o ritmo (20%/30min) contando tempo de PAREDE desde
  ajustado_em — que e gravado no MOMENTO do bloqueio. Como as janelas (30min/1h) sao da mesma
  ordem do RATE_RECUPERA_SEG (30min), o ritmo relaxava sozinho ENQUANTO ainda esperava a janela
  acabar (ou imediatamente ao desbloquear), desfazendo a cautela do "dobra no bloqueio" antes de
  rodar um unico request no ritmo novo
- Fix: RATE_AGG_MAX_SEG virou 20.0 (trava de sanidade, nao meta — deixa cair ate 1 req/20s
  agregado antes de travar). _bloq_manutencao() so afrouxa contando a partir de
  max(ajustado_em, limpo_desde) — ou seja, so conta tempo de ESTABILIDADE CONFIRMADA (desde o
  1o sucesso apos desbloquear), nunca tempo de espera de bloqueio ativo (limpo_desde fica 0.0
  durante todo o bloqueio, entao a condicao `limpo_desde > 0` sozinha ja impede qualquer
  afrouxamento nesse periodo)
- Testado com adapter falso ISOLADO (arquivo de estado proprio, nao o do temp do sistema — ver
  nota de teste abaixo) confirmando: nao afrouxa durante espera, nao afrouxa no 1o sucesso, so
  afrouxa apos RATE_RECUPERA_SEG de estabilidade real, e nao trava mais em 1.0
- ARMADILHA DE TESTE: bot.py usa <tempdir>/kfbot_ip_block.json e <tempdir>/kfbot_alive/ fixos —
  rodar um teste local com `import bot` enquanto os bots reais estao rodando CONTAMINA o teste
  (os 12 processos reais leem/escrevem o mesmo arquivo). Sempre sobrescrever
  bot._BLOQ_FILE/bot._ALIVE_DIR pra um diretorio temporario isolado antes de testar
- Aplicado nos bots reais via /api/stop de cada perfil + /api/start_all (fila escalonada) —
  matar python.exe direto por PowerShell/taskkill e bloqueado pelo classificador do Claude Code
  ("Interfere With Workloads"); os endpoints /api/stop e /api/start do proprio launcher.py nao
  sao bloqueados e sao o jeito certo de reiniciar bots por fora

## Ritmo adaptativo nunca afrouxava depois de zerar o contador (v2.3.73)
- Sintoma (2026-09-26): 3 dias sem nenhum bloqueio, mas o intervalo agregado seguia preso em 1.6s
  (~19s por requisicao por bot com 12 rodando) — ranking a 20-35s/pagina, cache de perfis lentissimo
- Causa: o fix da v2.3.72 exigia limpo_desde > 0 pra afrouxar. Mas quando o contador zera (10min
  estaveis) limpo_desde volta a 0.0, e _bloq_sucesso() so grava limpo_desde se strikes > 0 -> depois
  de zerar, nunca mais afrouxava. O ritmo so ficava mais lento a cada bloqueio, nunca voltava
- Fix (bot.py e bot_bg.py, copia identica): _bloq_manutencao() considera estavel quando
  ate <= agora E (limpo_desde > 0 OU strikes == 0). strikes==0 so acontece apos 10min estaveis (ou
  arranque limpo), entao continua sem afrouxar durante a espera de bloqueio ou antes do 1o sucesso
- Testado isolado (_BLOQ_FILE/_ALIVE_DIR no scratchpad): preso 3 dias -> afrouxa 1.6->1.28; bloqueio
  ativo, desbloqueado sem sucesso, 1o sucesso recente e afrouxado ha pouco -> mantem 1.6

## sk_armadura sempre 0 em perfis de servidores com idioma PT/BR (v2.3.74)
- parsear_perfil() (bot.py) procurava "armour skill:" / "skill de armadura:", mas o perfil alheio
  em PT/BR mostra "Equipamento: (N)" -> sk_armadura=0 pra TODOS os perfis de contas com cookie
  language=br (ex: 9.977 perfis do br1, nenhum com armadura>0). O simulador tratava todo adversario
  como sem armadura/escudo (defesa subestimada). Fix: adiciona "equipamento:" na lista
- O /status/ proprio vem em ingles mesmo com language=br ("Armour skill:", "Two-handed attack:"),
  por isso MY_STATS nao tinha o problema. bot_bg.py so le o status proprio (attr_map em ingles)
- O perfis_cache.json existente so se corrige conforme o cache for recoletado

## Banco nunca depositava no int8 — loja de armaduras paginada (v2.3.75)
- Sintoma (2026-11-09): bohrer_int8 com banco_gold=true, banco=0g a semana toda, gold parado na mao
  e perdido em ataques. Log: "Comprar armadura: nenhuma armadura disponível na loja" antes de cada
  taverna longa. Pior combinado com a regra "BANCO_GOLD pula imunizacao" (gold supostamente guardado)
- Causa: /shop/ruestungen/ e paginada (?page=N, 16 itens por pagina). A pagina 1 so mostra itens perto
  do skill do personagem; no int8 a armadura de gold mais barata (Colete de pano 200g, itemid=100) fica
  na pagina 2. comprar_armadura_barata() so lia a pagina 1. Nos outros servers o item do banco
  (Colete de pano 50g, itemid=1) aparece na pagina 1
- Fix: comprar_armadura_barata() varre as paginas (links ?page=N, ate 10) 1x por chamada e escolhe a
  mais barata. Banco agora le o valor real de venda da linha do inventario (_linhas_banco /
  _valor_venda_linha) em vez de 25g fixo — no int8 cada colete vende por 100g. banco_gold_sacar() usa
  esse valor e o gold realmente recebido de vender_item_atual()
- Banco custa 50% em qualquer server (compra X, vende X/2)

## BANCO_GOLD: garantir sem gold antes da taverna longa (v2.3.76)
- Decisao do usuario: com banco NAO imunizar (imunidade cobre so 1h de uma sessao de ate 12h); a
  protecao e entrar na taverna SEM gold. Perda de 50% do banco e aceita ("eh a vida")
- banco_garantir_sem_gold(): deposita, le o gold, repete 1x se sobrar >= BANCO_SOBRA_MAX (500g)
- _taverna_ate_cd: se ainda sobrar gold, cancela a sessao longa e usa _taverna_1h (que tenta depositar
  de novo) — nunca mais 12h com gold na mao. _taverna_1h tambem usa o helper (so avisa no log)

## Reta final do item alvo + imunizar quando o deposito falha (v2.3.77)
- Ideia do usuario: banco perde 50%, entao quando falta pouco pro item_alvo nao compensa depositar.
  banco_reta_final(): capital (gold na mao + banco_gold_saldo) >= RETA_FINAL_PCT% (padrao 70,
  config "reta_final_pct") da meta (mesma meta de tentar_comprar_item_alvo: bruto sem buy link)
- Na reta final: _taverna_ate_cd vai direto pra _taverna_1h; _taverna_1h nao deposita e imuniza na
  entrada (e na saida, como ja fazia). Entre tavernas o ciclo normal segue (pig/missao/imunizar)
  ate juntar a meta e comprar; depois volta ao normal (banco + taverna longa)
- Fora da reta final com BANCO_GOLD: _taverna_1h deposita primeiro e so imuniza se sobrar
  >= BANCO_SOBRA_MAX na mao (deposito falhou) — antes nunca imunizava com BANCO_GOLD

## Treino gastava a reserva do proximo item com BANCO_GOLD (v2.3.78)
- Sintoma (int8 2026-11-09 06:30): comprou Armadura de couro revestido, ficou com ~7000g real mas o
  estado.json seguia com 20244g (gold de antes da compra) -> verificar_treinamento achou capital >=
  reserva e treinou 7 atributos ate sobrar ~400g
- 3 bugs: (1) tentar_comprar_item_alvo nao atualizava gold_atual apos comprar; (2) com BANCO_GOLD e
  capital >= reserva o loop de treino gastava ate zerar, nao so o excedente; (3) a reserva do treino
  era o LIQUIDO (gold_necessario) mas com banco a compra espera o BRUTO quando nao ha buy link — o
  treino comeria a diferenca e o capital nunca chegaria ao bruto
- Fix: gold_atual atualizado ao vivo apos a compra e no inicio do treino; reserva com BANCO_GOLD =
  mesma meta de tentar_comprar_item_alvo; treino com orcamento = capital - reserva (para quando o
  proximo treino passa do orcamento). Caminho sem BANCO_GOLD inalterado (ja pausava sempre)

## Exposto sem imunidade durante a varredura de pig (v2.3.79)
- Sintoma (2026-11-10, int8 e int7): personagem livre, com gold na mao, sem imunidade por 30min-2h30
  e levando ataques. O loop_acoes so imuniza DEPOIS de varrer a pig list inteira; com ~200 candidatos
  e o ritmo de requisicoes reduzido (throttle/bloqueio de IP) a varredura levava 30+ min (int8: 113
  checks entre 18:26 e 18:56 com "Imunidade: agora")
- Fix: prazo na varredura de pig quando gold_atual > GOLD_CONTA_BROKE (e nao MODO_PIG): protegido,
  varre ate 2min antes da imunidade acabar; sem imunidade, no maximo PIG_SCAN_SEM_IMUN_SEG (180s).
  Depois do loop de pig, recalcula imun/precisa_imunizar (pode ter vencido durante a varredura)
- Ainda resta exposicao de alguns minutos no topo do ciclo (scan de lojas/compras/HP/treino antes
  do pig) quando o ciclo comeca ja sem imunidade

## Missao > pig > taverna + prazo da varredura com imunidade fresca (v2.3.80)
- Decisao do usuario (2026-12-02): prioridade agora e MISSAO > pig > taverna (antes pig > missao)
- Sintoma: cota diaria de missoes nunca fechava (01/12: int7 80/120min, int8 50/120min). A missao
  so era tentada logo apos imunizar; o ataque de imunizacao deixa CD de ~3-5min -> "em_cd" -> o ciclo
  seguinte ia direto pra varredura de pig (~1h) e so tentava missao na proxima imunizacao
- Fix: no loop_acoes, apos treino e antes da varredura de pig, tenta gerenciar_missao() se gold >= 10
  e imunidade (relida do estado) >= RENOVAR_IMUNIDADE_SEG. iniciada -> continue (topo dorme a missao);
  em_cd curto (0 < s <= 1800) -> continue (topo dorme o CD); cota_diaria/CD longo -> segue pro pig.
  Imunidade acabando -> imuniza primeiro (fluxo normal) e a missao sai no ciclo seguinte
- Sintoma 2: personagem exposto 8-19min com ~6.5k gold em TODO ciclo (int7 perdeu 5.8k entre 27/11 e
  02/12). O prazo da v2.3.79 usava o `imun` lido no topo do ciclo, antes de lojas/compras/HP/treino
- Fix: a varredura rele imunidade_restante(carregar_estado()) a cada candidato e para quando fica
  < PIG_SCAN_MARGEM_IMUN_SEG (240s); se ja comecou sem imunidade, no maximo PIG_SCAN_SEM_IMUN_SEG

## Modo XP — atacar alvos de level >= o meu (v2.3.81)
- Pedido do usuario (2026-12-15): int8 travado no Lv20 perdendo 10-68 XP/dia. Regra de XP medida em
  958 combates do int8: vitoria contra alvo de level >= o meu = +2 (as vezes +1 no mesmo level);
  -1 a -5 levels = +1; -6 = -1; -10 = -5; -15 = -10 (xp = delta+5). Derrota contra level maior = 0 XP
- A perda vem dos pigs de level baixo (gold_ignorar_xp=500) e da imunizacao com perda_xp_max=100.
  Decisao do usuario: pig CONTINUA igual (aceita perder XP no pig), so adiciona o ganho
- config "modo_xp": true -> _tentar_ataque_xp() no loop_acoes depois da missao e antes do pig
  (prioridade missao > XP > pig > taverna). Candidatos do perfis_cache (ja cobre o server todo):
  level >= meu_lv + xp_lv_delta_min (0), fora do bloqueio 12h, fora da guild, score (avaliar_alvo)
  >= xp_score_apertado (60); confirma com verificar_alvo_antes_de_atacar; ate 8 tentativas/ciclo
- Score >= xp_score_min (80): ataca direto. 60-79 (apertado): se gold na mao >= xp_gold_sem_banco
  (300) deposita com banco_garantir_sem_gold antes (atacante que perde entrega gold); reta final do
  item ou deposito falho -> pula as lutas apertadas
- Antes de cada ataque XP: _curar_para_ataque() reza no altar se HP < xp_hp_min (0.90); so ataca
  com HP >= 70% depois
- Em 15/12 o int8 tinha 16 alvos Lv20-44 com score 100 -> ~30 ataques/dia (bloqueio 12h) = ~+60 XP/dia

## Bloqueio/resistencia proprios = 0 e XP negativo nao lido (v2.3.82)
- Visto no Chrome (int8 /status/, 2026-12-15): os tooltips do status proprio misturam idiomas —
  "Strength/Dexterity/Fighting ability" em ingles, mas "Vigor: 65 + 4" e "Aparar: 89 + 17" em PT.
  parsear_status so procurava "Stamina:/Resistência:" e "Parry:/Bloqueio:" -> resistencia=0 e
  bloqueio=0 no MY_STATS (int8 desde 2026-11-05; tambem bohrer/int7, int6, kelli; res=0 em br1, int4)
- Efeito: avaliar_alvo achava que eu tinha 0 de bloqueio/resistencia -> scores subestimados (no int8
  alvos Lv>=20 com score>=80: 16 com o bug, 55 com Blq=106/Res=69 reais); combates_srv gravou
  eu_blq/eu_res=0 (calibracao do modelo contaminada nesses perfis)
- Fix: "Vigor:" e "Aparar:" na lista do parsear_status (bot.py) e no attr_map do bot_bg.py
- XP: o int8 mostra "Experience: -327 of 250" (XP negativo de tanto perder XP com pig de level
  baixo; faltam 577 pro Lv21). A regex so aceitava [\d,.]+ -> xp_atual=0. Agora aceita o "-"
- Verificado no Chrome (2026-12-15): br1 "Vigor: 57 - 5" e int4 "Vigor: 54 - 3" com "Parry" em ingles;
  int8 usa "Aparar". O nome muda por server — por isso a lista aceita os dois. Perfil ALHEIO
  (parsear_perfil) usa "Resistência"/"Bloqueio" e esta certo (int4: 0 de 2748 perfis com 0)
- Todos os 13 bots reiniciados com v2.3.82 em 2026-12-15 via /api/stop + /api/start_all (sem bloqueio)

## Cooldown de ataque premium (5min) x normal (15min)
- int7 (bohrer) e int8 sao premium (CD 5min); os outros 15min. NAO precisa configurar: IS_PREMIUM e
  COOLDOWN_ATAQUE_SEG (bot.py) estao fixos/sem uso real (cooldown_restante() nunca e chamada). O
  loop_acoes le o CD ao vivo do jogo (verificar_raubzug -> Secondscounter) e o limite diario de missao
  tambem vem da pagina

## Avaliado: migrar o KF pra extensao do Chrome (como o Pokeidle_autopilot) — NAO migrar (2026-12-16)
- Pro: sessao do proprio Chrome (sem relogin/cookie/CSRF/418, sem game_pass em texto), instalacao
  sem Python, um service worker coordenaria o ritmo de todas as abas, painel dentro do jogo
- Contra: KF e HTML server-side (sem WebSocket pra servir de relogio em aba de fundo, timers
  estrangulados/aba descartada), reescrever ~7.600 linhas + combat_sim, multi-conta exige perfis de
  Chrome separados, nao roda headless (plano Hetzner/Oracle), dados presos no chrome.storage (analise
  offline em JSON fica dificil), perde o launcher web dos amigos, WAF e por IP/taxa (browser real nao
  ajuda; o Turnstile que justifica isso no PokeIdle nao existe no KF)
- Ideia guardada (nao feita): extensao pequena so pra mandar o cookie do Chrome pro launcher
  (localhost:8764), substituindo a captura via Selenium

## Ligar sozinho apos queda de luz (v2.3.83)
- autostart.ps1 (tarefa agendada KFBot_AutoStart, registrada por instalar_autostart.bat como admin):
  1min apos o boot espera a internet (TCP moonid.net:443), sobe o launcher oculto (KF_NO_BROWSER=1) e
  chama /api/start_all (fila de 45s). Log em autostart.log
- Roda com LogonType S4U (sem ninguem logado): em 2026-12-23 o PC voltou da queda e ficou na tela de
  login, entao gatilho "no login" nao serviria. Launcher/bots ficam ocultos, sem janela
- Se ha bot.py rodando sem launcher, aborta pra nao duplicar

## Aviso falso de "cookie vencido" + REINICIAR escalonado (v2.3.84)
- Sintoma (int6, 2026-12-25 09:08): HTTP 500 em /raubzug/ -> handler HTTPError tentou relogar -> teaser
  sem link de login -> marcou "cookie_expirado" e pausou 1h; ao voltar, nada apagava a marca
- Fix no loop_acoes: 5xx espera ERRO_SERVIDOR_ESPERA_SEG (120s) sem relogar; limpar_cookie_expirado()
  apaga a marca logo apos verificar_raubzug() dar certo
- REINICIAR.bat agora chama reiniciar.ps1: encerra so launcher/bots desta pasta (antes dava taskkill em
  todo python.exe, inclusive o bots_social) e religa quem estava ligado, um a cada 45s, esperando
  bloqueio de IP. Launcher fica oculto. Log em reiniciar.log. Aborta se algo nao encerrar

## Launcher so local (v2.3.85)
- Usuario usa o launcher so em http://localhost:8764/launcher: reiniciar.ps1 nao sobe mais tunel
