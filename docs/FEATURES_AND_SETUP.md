# AquaGest — Módulos empresariais

Esta branch acrescenta módulos ao AquaGest existente, mantendo os registos anteriores e usando migrações aditivas.

## Módulos acrescentados

- Contratos e ligações: edição de ficha do consumidor, suspensão/reactivação, cadastro de ligações, contratos, pedidos de serviço e historial técnico de contadores.
- Importação e exportação comercial: importação CSV com cabeçalhos em português ou inglês; exportação CSV para Excel. Tipos de consumidor aceites: `domestic`, `commercial`, `industrial`, `institutional`, `public`.
- Ciclos de facturação: consolidação por período de facturas já geradas pela leitura do contador; não duplica facturas nem cria cobranças fictícias.
- Planos de pagamento: 2 a 24 prestações semanais, quinzenais ou mensais; cobrança parcial de prestação ligada à factura original.
- Caixa: abertura com fundo inicial, fecho e reconciliação com cálculo de diferença.
- Relatórios: facturas, pagamentos, leituras, clientes, reclamações, manutenção e antiguidade de dívida; exportação CSV.
- Rede GIS: zonas de abastecimento e pressão com geometria GeoJSON, ligação a activos/ramais e exportação GeoJSON.
- Campo offline: fila local de leituras com GPS opcional e sincronização posterior.
- Campanhas de leitura: distribuição de contadores activos por leitor e zona, controlo de conclusão automático e relatório de produtividade dos últimos 30 dias.
- Transferência de contadores: reassociação do contador e ligação a um novo consumidor, com evento técnico e auditoria numa única operação.
- Manutenção preventiva: periodicidade por activo, técnico, prioridade e custo estimado; geração das ordens de trabalho vencidas.
- Aprovações financeiras: pedidos de ajuste com separação entre solicitante e aprovador; a aprovação aplica a nota/ajuste e regista auditoria.
- Histórico de sessões: registo de abertura e saída explícita da aplicação por organização, sem guardar tokens, palavras-passe ou IP.
- Alertas operacionais: artigos abaixo do stock mínimo, amostras de água fora dos limites configurados e reservatórios com níveis percentuais baixos/altos.
- Validação de leituras: aprovação/rejeição no servidor. A rejeição anula a factura ainda não paga; não permite rejeitar quando já existem pagamentos confirmados.
- Documentos: armazenamento privado, links assinados de curta duração e metadados por organização.
- Auditoria: registo de eventos comerciais, financeiros, técnicos e administrativos.
- Preferências: moeda, idioma, fuso horário e preferências de notificação por utilizador.
- Manutenção avançada: atribuição de técnicos, custos, relatório de resolução e consumo de materiais de inventário em transacção. O custo real é composto por materiais consumidos e custos adicionais com histórico auditável.
- Interrupções: planeamento e registo de interrupções, activos/zonas, impacto e reposição prevista.
- Portal do consumidor: após associação segura de uma conta autenticada a um consumidor, permite consultar facturas, pagamentos, leituras, contratos, planos e submeter pedidos.
- Multi-organização: utilizadores com várias associações podem mudar de organização no menu lateral.

## Migrações Supabase

Executar pela ordem, sem apagar tabelas existentes:

1. `202612300016_aquagest_commercial_billing_portal.sql`
2. `202612300017_aquagest_maintenance_parts.sql`
3. `202612300018_aquagest_payment_plans_reading_review.sql`
4. `202612300019_aquagest_rpc_privilege_hardening.sql`
5. `202612300020_aquagest_legacy_rpc_privilege_hardening.sql`
6. `202612300021_aquagest_foreign_key_indexes.sql`
7. `202612300022_aquagest_rls_portal_performance.sql`
8. `202612300023_aquagest_reading_campaigns_meter_transfer_preventive.sql`
9. `202612300024_aquagest_reading_campaign_assignment_index.sql`
10. `202612300025_aquagest_financial_approvals_session_history.sql`
11. `202612300026_aquagest_operational_alert_thresholds.sql`
12. `202612300027_aquagest_enforce_financial_maker_checker.sql`
13. `202612300028_aquagest_approval_session_rpc_only_writes.sql`
14. `202612300029_aquagest_final_foreign_key_indexes.sql`
15. `202612300030_aquagest_merge_portal_rls_policies.sql`
16. `202612300032_aquagest_organization_profile_registration.sql`
17. `202612300033_aquagest_private_organization_profile_rpcs.sql`
18. `202612300034_aquagest_security_audit_hardening.sql`
19. `202612300035_aquagest_session_metadata_allowlist.sql`
20. `202612300036_aquagest_inventory_movement_hardening.sql`
21. `202612300037_aquagest_maintenance_consumption_hardening.sql`
22. `202612300038_aquagest_maintenance_cost_ledger.sql`

As migrações criam tabelas com RLS, políticas por organização, funções RPC e o bucket privado `aquagest-documents`. As funções privilegiadas ficam no schema interno `private`; as funções RPC públicas são invocadoras `SECURITY INVOKER`, e os papéis `anon` não têm permissão de execução. Confirmar a aplicação na tabela de migrações e executar os Security/Performance Advisors.

## Configuração externa obrigatória

- SMS: configurar os segredos do fornecedor usados por `dispatch-sms-queue`.
- Convites e email: configurar SMTP/serviço de email usado por `invite-member`.
- Pagamentos M-Pesa, e-Mola, mKesh e cartões: a interface permite registar pagamentos e referências; não existe gateway live sem contrato, credenciais, callbacks e testes de liquidação do fornecedor.
- Auth: activar a protecção contra palavras-passe comprometidas em Authentication → Settings → Password Security.
- Backups automáticos e recuperação integral: configurar a retenção/PITR e backups do projecto Supabase, e testar uma restauração num projecto separado. A exportação CSV/GeoJSON/JSON da aplicação não substitui um backup integral.
- Alertas automáticos recorrentes: dependem de agendamento/cron e credenciais do canal. Os módulos registam os dados e estados, mas não simulam envio de SMS/email.

## Operação

- As leituras sincronizadas são processadas pelo RPC do servidor; a fila offline local não deve ser apagada antes da sincronização.
- O ciclo de facturação agrupa facturas existentes: o processo de leitura é que calcula consumo e emite a factura.
- A análise de anomalias é uma sinalização estatística para revisão humana, não substitui verificação do contador.
- Campanhas de leitura atribuem os contadores activos existentes no momento da criação; novos contadores precisam de nova campanha.
- A criação de ordens preventivas está disponível manualmente; a execução periódica automática requer Supabase Cron.
- Alertas de qualidade de água usam limites definidos pelo operador com base nas normas aplicáveis; não são valores legais predefinidos.
- O histórico de sessão regista abertura da aplicação e saída explícita; não é um registo forense completo de sessões do servidor.
- GeoJSON pode ser criado/importado por ferramentas GIS externas e depois colado no módulo de zonas.

## Build e distribuição

A versão desktop deve ser incrementada em cada release para o Electron auto-updater. O workflow de Windows cria o instalador e publica a release GitHub; é necessário verificar o resultado da Actions e instalar a primeira versão que contém o mecanismo de actualização automática.
