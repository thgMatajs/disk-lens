<div align="center">

<img alt="" src="docs/images/icon.png" width="112">

# Disk Lens

**Veja para onde foi o espaço do seu Mac e limpe sem perder trabalho.**

Aplicativo nativo de macOS, feito para quem programa: entende Xcode, Gradle, npm, simuladores e worktrees do git.

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-1b1c18?logo=apple&logoColor=white)
![Swift 6](https://img.shields.io/badge/Swift-6-f05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-nativo-4c6a1a)
![Sem dependências](https://img.shields.io/badge/depend%C3%AAncias-0-4c6a1a)
[![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-4c6a1a)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.png">
  <img alt="Visão geral: 143 GB livres de 994 GB, divididos por tipo de uso, com o que dá para recuperar e o que cresceu desde a última varredura" src="docs/images/overview-light.png" width="860">
</picture>

</div>

> *Disk Lens is a native macOS disk analyzer and cleaner for developers. It shows what fills your disk, explains the cost of removing each item, and refuses to delete anything holding unsaved git work. The interface is in Brazilian Portuguese.*

## Por que mais um limpador de disco

O disco de quem programa enche de um jeito próprio: builds, caches, simuladores, worktrees esquecidas. A maioria volta sozinha no próximo build. O problema é a parte que não volta.

O Disk Lens separa as duas coisas. Cada sugestão diz **quanto ocupa** e **o que você perde ao apagar**. Antes de remover, ele confere o git e os arquivos abertos. Na dúvida, o item fica.

## O que ele faz

- **Visão geral:** mostra a divisão do disco, as maiores pastas e o que cresceu desde a última varredura.
- **Explorar:** abre um mapa proporcional de cada pasta, até chegar ao que ocupa espaço.
- **Limpeza:** sugere builds, caches, versões antigas, simuladores, instaladores e registros.
- **Worktrees:** lista as cópias de trabalho do git e diz quais estão prontas para sair e quais têm trabalho pendente.
- **Arquivos grandes e histórico:** acha arquivos esquecidos e guarda a evolução do disco, só no seu Mac.
- **Barra de menus:** o espaço livre fica sempre à vista.

### Limpeza que explica o custo

Cada item recebe uma etiqueta. **Regenera** volta sozinho. **Pede atenção** dá para apagar, mas custa algo. **Só visualizar** o Disk Lens mostra, mas nunca remove.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/cleanup-dark.png">
  <img alt="Tela de limpeza, com itens agrupados por categoria, o custo de apagar cada um e o total selecionado" src="docs/images/cleanup-light.png" width="860">
</picture>

### Worktrees sem susto

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/worktrees-dark.png">
  <img alt="Tela de worktrees: uma pronta para remover, uma com alterações não commitadas e uma com arquivo .env local" src="docs/images/worktrees-light.png" width="860">
</picture>

### Um mapa do disco

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/explorer-dark.png">
  <img alt="Tela Explorar, com um mapa proporcional das pastas e a lista ordenada por tamanho" src="docs/images/explorer-light.png" width="860">
</picture>

<sub>As telas usam um disco inventado.</sub>

## Como instalar

Ainda não há versão pronta para baixar: você gera o aplicativo no seu Mac. É preciso ter o macOS 15 ou mais novo e o Xcode com Swift 6.

1. Baixe e gere o aplicativo:

   ```bash
   git clone https://github.com/thgMatajs/disk-lens.git
   cd disk-lens
   scripts/build-app.sh
   open dist
   ```

2. Arraste o **Disk Lens** para a pasta Aplicativos e abra.
3. Libere o **Acesso Total ao Disco** em Ajustes do Sistema > Privacidade e Segurança. Sem isso, a Lixeira e os dados de outros aplicativos ficam invisíveis.
4. Clique em **Varrer o disco**.

O build padrão usa uma assinatura local, e cada novo build exige liberar o acesso de novo: remova o Disk Lens da lista e adicione outra vez. Para evitar isso, gere com `SIGN_IDENTITY` apontando para um certificado de desenvolvimento.

## Como ele protege os seus dados

A varredura só lê. Toda remoção passa por um único ponto do código, que confere cada item antes de apagar.

**O item fica onde está quando:**

- um processo do seu usuário está com um arquivo dele aberto, ou não foi possível conferir;
- há dentro dele um repositório git com arquivo novo, alteração não commitada, commit sem push ou stash;
- uma worktree depende dele, ou alguma pasta dele não pode ser lida;
- ele está fora da sua pasta pessoal e dos temporários do Claude Code;
- ele guarda chaves, senhas, Mail, Mensagens, o iCloud Drive ou o interior de um `.git`;
- ele está numa pasta que você marcou como protegida.

**Na hora de apagar:**

- Arquivos vão para a Lixeira por padrão. Worktrees e simuladores são apagados direto, e a tela avisa.
- Uma worktree sai por `git worktree remove`, sem `--force`, e a branch continua no repositório.
- "Esvaziar a Lixeira" roda antes dos outros itens, para não levar junto o que acabou de ir para lá.

**Repositórios de terceiros:** um repositório baixado pode trazer uma configuração que executa programas quando o git o lê. O Disk Lens desliga esses recursos, não acessa a rede nessas leituras e não inspeciona repositórios que definem filtros próprios.

**Privacidade:** não há telemetria. O único envio é a consulta de PRs, que só acontece quando você clica. Ela usa o seu login do `gh` e informa ao GitHub o nome do repositório e das branches.

## Limites conhecidos

Leia antes de confiar uma limpeza grande a ele:

- **Arquivos ignorados pelo git**, como `.env`, não impedem a remoção de um clone. Nas worktrees, eles aparecem como aviso.
- **Discos de máquinas virtuais** são protegidos nos locais padrão do Docker, do Colima e do UTM. Um disco solto em outra pasta pode ser apagado se você o escolher.
- **Fototecas** são protegidas, mas uma pasta comum que contenha uma delas não é. O mesmo vale para backups de iPhone.
- **Mesa e Documentos sincronizados com o iCloud:** apagar aqui apaga nos outros aparelhos.
- **Commit fora de uma branch** e marcado só com uma tag local não conta como trabalho pendente.
- **Alguns caches guardam clones do git**, como o do pre-commit. Se um deles parecer ter commit sem push, o cache fica, mesmo que pudesse sair.
- **Sessão do Claude Code aberta, mas parada**, pode não ser detectada. Confira antes de limpar os temporários dela.
- **O uso dos arquivos** é conferido uma vez por limpeza e não enxerga processos de outros usuários nem do sistema.
- **Tamanhos:** cópias do APFS que dividem espaço contam mais de uma vez. Por isso a tela final mostra o ganho medido no disco.

## Desenvolvimento

```bash
swift test                    # testes do núcleo, só em pastas temporárias
scripts/build-app.sh          # gera e assina dist/Disk Lens.app
scripts/make-screenshots.sh   # refaz as imagens deste README
```

| Pasta | O que tem |
|---|---|
| `Sources/DiskLensCore` | varredura, sugestões, git, regras de segurança e limpeza |
| `Sources/DiskLens` | telas em SwiftUI |
| `Tests/DiskLensCoreTests` | testes, com uma suíte para cada forma conhecida de perder dados |
| `Support` | fontes, ícone e Info.plist |

Em builds de desenvolvimento, `DiskLens --render <pasta>` varre o disco e salva cada tela em PNG. Essas imagens mostram nomes reais das suas pastas: não as publique. Com `--demo`, ele usa o disco inventado.

Achou um jeito de o Disk Lens apagar o que não devia? [Abra uma issue](https://github.com/thgMatajs/disk-lens/issues) com os passos. Esse é o tipo de defeito que mais importa aqui.

## Licença e créditos

O código está sob a [licença MIT](LICENSE): use, mude e distribua, mantendo o aviso de copyright.

As fontes [DM Sans](https://github.com/googlefonts/dm-fonts) e [Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans) não entram na licença MIT: seguem a SIL Open Font License 1.1, com o texto em `Support/Fonts`. O visual segue os tokens do MeoBonsai.
