# Dauntless Forever no Linux (Wine)

Guia e scripts para instalar, executar offline/solo e hospedar partidas do [Dauntless Forever](https://github.com/addison2k/DauntlessForever) em um prefixo Wine 64-bit no Linux.

## Scripts desta pasta

- **`install.sh`** — cria o prefixo Wine e configura todas as dependências, correções e o launcher.
- **`launch.sh`** — inicia o launcher do Dauntless Forever (`--no-sandbox`, `WINEDLLOVERRIDES="dxgi=n,b"`, `WINEFSYNC=1`).
- **`stop.sh`** — encerra todos os processos residuais do prefixo (`wineserver -k`).

## Pré-requisitos

Tenha instalados no sistema:

- `wine` (64-bit)
- `winetricks`
- `curl`
- `unzip`
- `sha256sum`

## Instalação (em uma pasta ou PC novo)

```bash
chmod +x install.sh
./install.sh /caminho/do/novo/prefixo
```

Se omitir o argumento, o script instala na própria pasta onde está localizado.

### O que o `install.sh` faz

1. Cria um prefixo Wine 64-bit configurado como Windows 10 (`win10`).
2. Instala via `winetricks`: `vcrun2022`, `d3dcompiler_47`, `xinput`, `xact`, `dxvk` e `corefonts`.
3. Configura o registro do Wine:
   - `HKCU\Software\Wine\DllOverrides`: `dxgi=native,builtin` (para o proxy `dxgi.dll` do servidor local funcionar com DXVK).
   - `HKCU\Environment` e `User Shell Folders` (`Local AppData` / `AppData` apontando para `%LOCALAPPDATA%` / `%APPDATA%`), corrigindo o bug do Wine em que `SHGetKnownFolderPath(FOLDERID_LocalAppData)` ignora variáveis sobrescritas por processo — essencial para cliente e servidor encontrarem seus arquivos `Game.ini`/`Engine.ini` isolados.
4. Baixa, valida o SHA-256 e extrai o **Dauntless Forever v0.2.10** em `drive_c/Games/DauntlessForever/`.
5. Instala o **PowerShell 7.4.22** em `drive_c/pwsh/` (alias `powershell.exe`), remove os stubs do Wine em `System32`/`SysWOW64` e adiciona `C:\pwsh` ao início do `Path`.
6. Instala dois shims compatíveis com Wine (carregados automaticamente mesmo com `-NoProfile`):
   - `CimCmdlets`: `Get-CimInstance` (`Win32_Process` lendo `CommandLine` via PEB x64 + fallback de `server*.json`, `Win32_OperatingSystem` e `Win32_Processor` via `Z:\proc\`).
   - `NetTCPIP`: `Get-NetUDPEndpoint` e `Get-NetTCPConnection` lendo `Z:\proc\net\*`.
7. Instala `bsdtar.exe` estático Win64 (`libarchive v3.8.12`) como `C:\pwsh\tar.exe` (evita erros `spawn tar.exe ENOENT` em ferramentas como UE4SS/Infinite).
8. Gera `launch.sh` e `stop.sh` portáteis e executa a verificação final de todo o ambiente.

> **Atenção:** o script baixa os pacotes iniciais (~270 MB). Na primeira abertura do launcher, baixar a build do jogo (~11–15 GB direto da CDN da Epic) também exige internet; depois disso, o modo solo funciona offline.

## Uso normal (Solo / Offline)

Para iniciar o launcher:

```bash
./launch.sh
```

Na primeira execução:

1. Escolha seu nome de Slayer.
2. Selecione a versão no topo:
   - **1.6.2** — Reforged inicial (mais estável para solo/offline).
   - **1.14.7** — última build pré-Awakening (mais conteúdo).
3. Clique em **Download** e aguarde o setup automático terminar.
4. Clique em **Play Solo** / **Play offline** para jogar sozinho localmente.

Para encerrar processos presos caso o jogo não feche direito ou não abra novamente:

```bash
./stop.sh
```

---

## Como hospedar para amigos usando ZeroTier

O backend do Dauntless Forever (`recorder-1147.js`) **já aceita conexões das faixas privadas do ZeroTier** (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16` e `100.64.0.0/10`) e recusa IPs públicos da internet.

### 1. Libere as portas no firewall do host (apenas na interface ZeroTier `zt+`)

- **Build 1.14.7:**
  - TCP `63000-63027` (backend)
  - TCP `5222` (chat dentro do jogo)
  - UDP `8780-8787` (Ramsgate + até 7 hunts simultâneas)
- **Build 1.6.2:**
  - TCP `61000-61001` e UDP `8770-8777`

Exemplo usando `ufw` (para a build `1.14.7`):

```bash
sudo ufw allow in on zt+ to any port 63000:63027 proto tcp
sudo ufw allow in on zt+ to any port 5222 proto tcp
sudo ufw allow in on zt+ to any port 8780:8787 proto udp
```

### 2. Inicie o host apontando para o seu IP do ZeroTier

O `LAN - HOST.bat` do Windows usa cmdlets de Firewall do Windows (`New-NetFirewallRule` / `Get-NetIPConfiguration`) que não existem no Wine. No Linux/Wine, feche o launcher/jogo se estiverem abertos e execute (substitua `10.147.x.x` pelo seu IP do ZeroTier e `lamb` pelo seu usuário, se diferente):

```bash
WINEPREFIX=/home/lamb/Games/dauntless-forever \
WINEARCH=win64 \
WINEDLLOVERRIDES="dxgi=n,b" \
WINEFSYNC=1 \
RECORDER_BIND=0.0.0.0 \
RECORDER_PUBLIC_HOST=10.147.x.x \
wine powershell.exe -NoProfile -ExecutionPolicy Bypass -File \
'C:\users\lamb\AppData\Local\DauntlessForever\versions\1.14.7\tools\start.ps1'
```

Espere o seu jogo carregar em **Ramsgate** antes de os amigos se conectarem.

### 3. Como os amigos entram

1. Cada amigo precisa ter feito o **Set-up**, entrado no **Solo** uma vez, criado o personagem e **concluído o tutorial** (`multiplayer-join-check1147.js` bloqueia personagens novos sem tutorial).
2. Conectados à mesma rede ZeroTier, eles abrem `LAN - JOIN.bat` (Windows) ou rodam `tools\lan-join-1147.ps1` (Linux/Wine) e digitam **apenas o seu IP do ZeroTier** (ex.: `10.147.x.x`, sem porta).
3. O progresso de cada amigo continua salvo localmente no PC dele.

### Dicas

- **Alternativa sem ZeroTier nem firewall:** o próprio launcher possui **Host with friends** e **Host Mode** (servidor sem abrir janela do jogo), que usam os relays oficiais do Dauntless Forever e dispensam abrir portas. Use ZeroTier apenas se preferir conexão direta P2P.
- **Memória RAM:** cada instância de hunt aberta no servidor consome cerca de **3 GB de RAM** extras além de Ramsgate. Jogar em **party** faz todo mundo compartilhar a mesma instância de hunt.

---

## Solução de problemas

- **Erro ao iniciar / scripts não fazem nada depois de rodar `winetricks`:** executar `winetricks` pode disparar `wineboot -u` e recriar os stubs de `powershell.exe` do Wine. Se isso ocorrer, remova novamente:
  ```bash
  rm -f drive_c/windows/system32/powershell.exe \
        drive_c/windows/syswow64/powershell.exe \
        drive_c/windows/system32/WindowsPowerShell/v1.0/powershell.exe \
        drive_c/windows/syswow64/WindowsPowerShell/v1.0/powershell.exe
  ```
- **Jogo não abre ou portas presas da sessão anterior:** rode `./stop.sh` e tente novamente.
- **Logs para diagnóstico:** ficam em `drive_c/users/<usuario>/AppData/Local/DauntlessForever/launcher.log` e `.../versions/<build>/logs/`.
