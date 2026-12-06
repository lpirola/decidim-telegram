# Fixtures de updates do Telegram

**Origem: docs, substituir por captura real.**

Estes JSON foram montados à mão a partir dos objetos da documentação oficial da
Bot API (<https://core.telegram.org/bots/api>: `Update`, `Message`,
`CallbackQuery`, `ChatMemberUpdated`, `MessageEntity`; e
<https://core.telegram.org/bots/features> para deep links `?start=`/`?startgroup=`).
Ainda não há um bot de teste (depende do @BotFather), então nenhum destes payloads
foi observado de verdade. Ids, nomes e tokens são fictícios.

| Arquivo | Tipo de update |
| --- | --- |
| `private_message.json` | mensagem de texto em chat privado |
| `private_start_with_payload.json` | `/start <payload>` em chat privado (deep link `?start=`) |
| `callback_query.json` | clique em botão de inline keyboard (`callback_query`) |
| `group_reply_to_bot_message.json` | resposta (`reply_to_message`) a uma mensagem do bot num supergrupo |
| `my_chat_member_bot_removed.json` | `my_chat_member` com o bot removido do grupo (`status: left`) |
| `group_migrate_to_chat_id.json` | grupo migrado para supergrupo (`migrate_to_chat_id`) |
| `group_start_with_payload.json` | `/start@<bot> <payload>` num grupo (deep link `?startgroup=`) |
| `private_profile_command.json` | comando `/perfil` em chat privado |
| `private_unlink_command.json` | comando `/desvincular` em chat privado |

## Substituir por captura real

1. Crie o bot de teste no @BotFather e um grupo de teste com o bot.
2. Gere cada tipo de update acima (mensagem privada, `/start` via deep link, clique em
   botão, resposta a mensagem do bot no grupo, remoção do bot, migração para supergrupo).
3. Com o webhook **desligado** (`getUpdates` não funciona com webhook ativo), rode:

   ```sh
   TELEGRAM_BOT_TOKEN=... bin/capture_updates
   ```

   O script anonimiza ids, nomes e usernames e grava em `spec/fixtures/updates/captured_*.json`.
4. Revise os arquivos (nada de token nem dado real de terceiros), substitua os
   fixtures acima e atualize a linha de origem deste README.
