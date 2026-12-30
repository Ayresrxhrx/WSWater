# Configuração de SMS do AquaGest

O AquaGest usa Interweb Mozambique como adaptador inicial de SMS transaccional. O dispatcher já está publicado como Supabase Edge Function `dispatch-sms-queue`.

## Segurança e modo de teste

A função inicia sempre em modo `sandbox` se a variável `INTERWEB_SMS_MODE` não estiver definida. O Sandbox valida a chamada sem enviar SMS e sem consumir créditos. Só muda para produção quando o administrador configurar explicitamente `INTERWEB_SMS_MODE=production`.

## Configuração

1. Criar uma chave API Interweb com permissão `sms:write`.
2. No Supabase Dashboard do projecto AquaGest, abrir Edge Functions → Secrets.
3. Definir `INTERWEB_SMS_API_KEY` com a chave sandbox para testes.
4. Manter `INTERWEB_SMS_MODE=sandbox` durante os testes.
5. Depois de validar, adicionar a chave de produção e definir `INTERWEB_SMS_MODE=production`.

Nunca guardar a chave SMS no React, em variáveis `VITE_*`, no GitHub ou em ficheiros públicos.

## Comportamento

- Leituras geram notificações internas e uma mensagem SMS na fila.
- Depois de uma leitura, a aplicação chama o dispatcher.
- A função valida o JWT e a associação do utilizador à organização.
- O envio usa o ID da notificação como `Idempotency-Key`, evitando duplicação em tentativas repetidas.
- Os estados são actualizados para enviado, em fila, falhado ou simulado.
- Se a chave não estiver configurada, a mensagem permanece na fila.

## Custos

A página pública do fornecedor consultada indica preço por escalão, mínimo de compra de 1.000 créditos e tarifa inicial publicada de USD 0,025 por SMS até 1.000 créditos. Um SMS pode usar mais de um crédito conforme o comprimento e caracteres. Confirmar os preços no painel do fornecedor antes de comprar créditos. O remetente NETMSG pode ser usado sem Sender ID próprio; o Sender ID personalizado tem custo adicional.

Documentação do fornecedor: https://www.interweb.co.mz/en/sms-transaccional
