# Auditoria geral AquaGest — 30 de Dezembro de 2026

## Estado da revisão

- Repositório: `Ayresrxhrx/WSWater`
- Branch: `aquagest-foundation`
- Código do terminal: `33c8711770bbe85760f0c1806b68e9d0f7eef7c1`
- Migração final de segurança financeira: `33ad0776195e7db9be9820656c857ad4cd3bb0c8`
- Backend Supabase: projecto `ylzoartytjekefblrmko`
- CI TypeScript/Vite: sucesso no commit do terminal `33c8711770bbe85760f0c1806b68e9d0f7eef7c1` (run `52850281581`) e na migração final `33ad0776195e7db9be9820656c857ad4cd3bb0c8` (run `52850389681`).
- Verificação `node --check electron/main.cjs`: sucesso no CI e no job Windows.
- Instalador Windows: sucesso no run `52849854401`, commit `8856e554b85c954de2beabbe7d17fdb01f15467b`; o instalador da revisão de UI `33c8711770bbe85760f0c1806b68e9d0f7eef7c1` terminou com sucesso no run `52850281555` e publicou o artefacto `18282606162`.
- Migrações SQL desta revisão aplicadas ao projecto Supabase.

## Melhorias implementadas no recebimento

O fluxo antigo pedia primeiro uma factura. O terminal foi reorganizado para começar pelo consumidor:

1. Pesquisa por nome, código ou telefone.
2. Carregamento da conta do consumidor e das facturas pendentes.
3. Exibição da dívida total, número de facturas, última leitura e último consumo.
4. Lista de facturas com período, consumo, vencimento e saldo.
5. Opção para pagar uma factura específica ou liquidar o saldo total.
6. Preenchimento automático do valor devido; o operador pode registar um pagamento parcial.
7. Métodos: numerário, M-Pesa, e-Mola, mKesh, cartão, transferência bancária e outro.
8. Para numerário, cálculo do troco e validação do montante entregue.
9. Para pagamentos electrónicos, referência obrigatória antes do registo.
10. Emissão de recibo com número, método, referência, facturas abrangidas e discriminação dos valores.
11. Estado da última leitura visível no terminal (validada, por validar ou rejeitada), para o operador não confundir uma leitura submetida com uma leitura aprovada.

## Integridade financeira

Foi criada a tabela `payment_receipts` e a ligação `payments.receipt_id`.

A função `public.record_customer_payment` é um wrapper SECURITY INVOKER; a implementação transaccional vive no schema privado em `private.record_customer_payment`. O servidor:

- verifica a sessão e o perfil da organização;
- valida método, referência e montantes;
- bloqueia as facturas antes de calcular o saldo disponível;
- distribui pagamentos de dívida total pelas facturas mais antigas primeiro;
- actualiza pagamentos e saldos das facturas na mesma transacção;
- calcula e guarda o troco;
- utiliza uma chave de idempotência para impedir a repetição do mesmo recebimento após falhas de rede;
- bloqueia também a reutilização de uma referência electrónica já usada num recibo da mesma organização e método;
- grava auditoria do recibo.

Foram retiradas as permissões directas de INSERT, UPDATE e DELETE da role authenticated nas tabelas `payments` e `payment_receipts`. As alterações passam pelos RPCs autorizados. O RPC legado `record_payment` foi retirado da role `authenticated`; os pagamentos faseados continuam a usar o RPC específico do plano.

## Auditoria técnica

### Verificações concluídas

- TypeScript e Vite: CI bem-sucedido no commit do terminal `33c8711770bbe85760f0c1806b68e9d0f7eef7c1` e na migração seguinte `33ad0776195e7db9be9820656c857ad4cd3bb0c8`.
- Migrações: aplicadas no Supabase; funções, tabela de recibos e permissões verificadas por introspecção SQL.
- RLS: a auditoria deixou de reportar avisos de políticas sobrepostas nestas tabelas.
- Permissões: verificado que `authenticated` já não tem permissão directa para inserir ou actualizar linhas de pagamentos.
- Segurança do RPC: o endpoint público é invoker-safe e delega a operação para a implementação privada com validação explícita.
- RPC legado: `record_payment` já não pode ser executado por `authenticated`; foi removido o caminho de escrita antigo sem recibo.
- Duplicação de referência: o servidor bloqueia a reutilização de referência M-Pesa, e-Mola, mKesh, cartão ou transferência no mesmo método e organização.
- Electron: mantém `contextIsolation: true`, `nodeIntegration: false` e `sandbox: true`; a navegação interna foi limitada à página local e a permissão de geolocalização foi restringida à origem da aplicação.

### Erros encontrados e corrigidos

A primeira compilação do novo terminal falhou por dois erros TypeScript: conflito de nome entre o ícone `Map` e o construtor global `Map`, e utilização de um componente `ErrorText` que não existia em `App.tsx`. Ambos foram corrigidos e a compilação subsequente passou.

### Pendências identificadas

1. **Protecção de palavras-passe comprometidas:** o Supabase continua a reportar `auth_leaked_password_protection`. Esta opção deve ser activada em Authentication → Password Security no painel Supabase.
2. **Lockfile:** não foi encontrado `package-lock.json` no repositório. O CI usa `npm install`, pelo que a resolução de dependências não fica totalmente bloqueada a versões exactas transitivas.
3. **Testes automatizados:** o projecto não apresenta uma suite de testes unitários ou end-to-end configurada. O comando de build valida TypeScript e a compilação Vite, mas não substitui testes de interface e transacções com contas de teste.
4. **Gateways:** M-Pesa, e-Mola, mKesh, cartão e transferência aparecem como métodos de recebimento registado pelo operador. A confirmação automática junto dos fornecedores depende das respectivas APIs, credenciais e callbacks; não é simulada por esta alteração.
5. **Validação real:** o novo fluxo foi validado por compilação, migração, introspecção e revisão do código. Não foi executado um pagamento real nem uma sessão browser automatizada sobre dados de produção. A base de dados ligada não tinha facturas nem pagamentos de teste no momento da auditoria, por isso não foi possível testar uma transacção ponta a ponta.

## Critério de conclusão

O código passou a verificação de compilação TypeScript/Vite e as migrações de pagamento foram aplicadas e verificadas. Isto reduz os erros conhecidos, mas não é uma garantia absoluta de ausência de defeitos em todos os cenários. Antes da operação financeira real, é necessário testar o fluxo com consumidores e facturas de teste, validar recibos e trocos, e activar a protecção de palavras-passe comprometidas.


## Revisão funcional adicional — 1 de Janeiro de 2027

### Facturação e permissões
- Corrigidas as políticas RLS de late_fee_policies para permitir criação e actualização apenas por proprietário, administrador, gestor e financeiro.
- A taxa fixa do tarifário passou a representar um **mínimo de cobrança**: o subtotal é o maior valor entre consumo calculado e taxa mínima. Quando necessário, a factura discrimina o complemento até ao mínimo; o valor fixo não é somado ao consumo.
- A configuração de papel A4, 80 mm ou 58 mm é guardada no perfil da organização e aplicada aos documentos de facturação/recebimento.

### Contas e separação de perfis
- O ecrã Equipa apresenta apenas funções internas da organização e mostra os nomes de perfil em português.
- A função invite-member foi actualizada e publicada para criar uma conta com email e senha inicial, associando-a directamente ao perfil de colaborador. O endpoint exige JWT, valida a função do criador, não permite ao administrador criar outro administrador e não altera a senha de contas já existentes.
- A consulta de integridade efectuada não encontrou utilizadores ligados simultaneamente a registos de clientes e membros da equipa na organização ligada.

### GIS e reservatórios
- O editor de zonas permite desenhar polígonos clicando no mapa, desfazer pontos, limpar o desenho e pesquisar ruas, bairros, escolas e referências locais através do serviço de geocodificação.
- O ecrã principal de zonas apresenta o mapa com os polígonos guardados; clicar numa zona abre a edição.
- O mapa GIS principal apresenta zonas, activos, nós e segmentos de rede.
- O cadastro de reservatórios cria um activo georreferenciado com capacidade e localização seleccionada no mapa.
- A cartografia e o geocodificador dependem de serviços externos e da cobertura OpenStreetMap disponível em cada local.

### Inventário e relatórios
- Produtos distinguem artigos para venda de materiais de armazém e incluem descrição, código de barras, categoria, preço de venda e armazém.
- Foram adicionadas categorias e métodos de pagamento configuráveis, vendas POS, recibos imprimíveis e baixa transaccional de stock.
- O saldo por armazém é sincronizado com movimentos e vendas; as vendas validam permissões, método, referência quando exigida e stock disponível.
- Os relatórios passaram a incluir inventário, reservatórios e qualidade da água, exportação CSV compatível com Excel e impressão PDF.

### Leitura e UX
- A validação lista apenas leituras criadas por utilizadores com perfil Leiturista.
- Foram removidas da navegação as páginas secundárias indicadas: Rotas, Manutenção Avançada, Manutenção Preventiva, Compras e Fornecedores, Produção e Rede, Financeiro e Contabilidade e Atendimento e Clientes.
- Categorias e estados operacionais passaram a ter rótulos portugueses em várias áreas.

### Validação ainda necessária
- A compilação CI e a geração do instalador Windows devem concluir no último commit antes da distribuição.
- Não foram executados testes browser ponta a ponta com dados de teste para venda, pagamento, factura ou impressão física. Não foi feito ainda um teste real em Android; a responsividade foi tratada em CSS, mas precisa de validação num dispositivo.
- A geocodificação de escolas e pequenas referências depende de essas entidades existirem na base de dados cartográfica do fornecedor.
- Para venda em vários armazéns, os saldos por localização devem ser confirmados com uma transferência de stock de teste antes da operação diária.
