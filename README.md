# AquaGest

Plataforma cloud de gestão empresarial de abastecimento de água.

## Stack
React + TypeScript + Vite, Supabase Auth/PostgreSQL/RLS, MapLibre.

## Configuração
1. Aplicar a migração SQL em supabase/migrations.
2. Copiar .env.example para .env.local e preencher a URL e a chave publicável do Supabase.
3. Executar npm install e npm run dev.

## Segurança
Nunca colocar service_role ou chaves secret no frontend. O isolamento multiempresa é feito por org_id e RLS. As funções de leitura e pagamento validam sessão, organização e perfil autorizado.

## Integrações
Notificações previstas: in-app e SMS. O envio real de SMS requer gateway compatível com Moçambique e credenciais do fornecedor; não é simulado nesta fundação.

## Estado
Fundação inicial com autenticação, organização, clientes, contadores, tarifários, leituras com cálculo e criação de factura, listagens financeiras e estrutura de dados GIS/infraestrutura.