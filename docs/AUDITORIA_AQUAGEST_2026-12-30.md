# Auditoria geral AquaGest — 30 de Dezembro de 2026

## Estado da revisão

- Repositório: `Ayresrxhrx/WSWater`
- Branch: `aquagest-foundation`
- Último commit desta revisão: `9316657afb660548af7598304682469d6eb0bf38`
- Backend Supabase: projecto `ylzoartytjekefblrmko`
- Resultado funcional/estático: TypeScript e build Vite passaram no CI para o commit `f86fb74c5f069973507e54ccaa6253e1bfc20f66`; o CI do commit mais recente e o empacotamento Windows foram iniciados e ainda precisam de conclusão.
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
- grava auditoria do recibo.

Foram retiradas as permissões directas de INSERT, UPDATE e DELETE da role authenticated nas tabelas `payments` e `payment_receipts`. As alterações passam pelos RPCs autorizados.

## Auditoria técnica

### Verificações concluídas

- TypeScript e Vite: CI bem-sucedido no commit `f86fb74c5f069973507e54ccaa6253e1bfc20f66`.
- Migrações: aplicadas no Supabase; funções, tabela de recibos e permissões verificadas por introspecção SQL.
- RLS: a auditoria deixou de reportar avisos de políticas sobrepostas nestas tabelas.
- Permissões: verificado que `authenticated` já não tem permissão directa para inserir ou actualizar linhas de pagamentos.
- Segurança do RPC: o endpoint público é invoker-safe e delega a operação para a implementação privada com validação explícita.
- Electron: mantém `contextIsolation: true`, `nodeIntegration: false` e `sandbox: true`; a navegação interna foi limitada à página local e a permissão de geolocalização foi restringida à origem da aplicação.

### Erros encontrados e corrigidos

A primeira compilação do novo terminal falhou por dois erros TypeScript: conflito de nome entre o ícone `Map` e o construtor global `Map`, e utilização de um componente `ErrorText` que não existia em `App.tsx`. Ambos foram corrigidos e a compilação subsequente passou.

### Pendências identificadas

1. **Protecção de palavras-passe comprometidas:** o Supabase continua a reportar `auth_leaked_password_protection`. Esta opção deve ser activada em Authentication → Password Security no painel Supabase.
2. **Lockfile:** não foi encontrado `package-lock.json` no repositório. O CI usa `npm install`, pelo que a resolução de dependências não fica totalmente bloqueada a versões exactas transitivas.
3. **Testes automatizados:** o projecto não apresenta uma suite de testes unitários ou end-to-end configurada. O comando de build valida TypeScript e a compilação Vite, mas não substitui testes de interface e transacções com contas de teste.
4. **Gateways:** M-Pesa, e-Mola, mKesh, cartão e transferência aparecem como métodos de recebimento registado pelo operador. A confirmação automática junto dos fornecedores depende das respectivas APIs, credenciais e callbacks; não é simulada por esta alteração.
5. **Validação real:** o novo fluxo foi validado por compilação, migração, introspecção e revisão do código. Não foi executado um pagamento real nem uma sessão browser automatizada sobre dados de produção.

## Critério de conclusão

O código passou a verificação de compilação TypeScript/Vite e as migrações de pagamento foram aplicadas e verificadas. Isto reduz os erros conhecidos, mas não é uma garantia absoluta de ausência de defeitos em todos os cenários. Antes da operação financeira real, é necessário testar o fluxo com consumidores e facturas de teste, validar recibos e trocos, e activar a protecção de palavras-passe comprometidas.
