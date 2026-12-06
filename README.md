# decidim-telegram

Canal Telegram para organizações Decidim (0.32.x): webhook seguro, vínculo de
identidade, grupos por espaço participativo e avisos de reuniões e debates.

O que faz (Fase 1):

- admin da organização cadastra, testa, registra o webhook e pausa o bot em `/admin/telegram`;
- o participante vincula a conta por deep link de uso único (15 min), vê e desfaz o vínculo
  na conta; `/perfil` e `/desvincular` no privado do bot;
- admin do espaço liga um grupo do Telegram ao processo, assembleia ou conferência;
- reuniões e debates novos e públicos são anunciados nos grupos ligados;
- "Receber link" envia o link online da reunião no privado, só a quem tem acesso;
  inscritos vinculados recebem o lembrete de reunião próxima.

## Instalação

```ruby
gem "decidim-telegram", git: "https://github.com/lpirola/decidim-telegram.git", ref: "<sha>"
```

```sh
bundle install
bin/rails railties:install:migrations FROM=decidim_telegram
bin/rails db:migrate
```

### Operação

- O token e o secret do bot ficam no banco, cifrados com `secret_key_base`; não há variável
  de ambiente a configurar.
- O webhook (`POST /telegram/webhooks/:id`) precisa de HTTPS público no host da organização.
  Um proxy que reescreva o `Host` faz o webhook recusar os updates.
- O `Rack::Attack` do core (100 req/min por IP) também vale para o webhook.
- Agende `bin/rails decidim_telegram:purge_inbound_updates` (cron ou similar) para apagar
  updates antigos e vínculos de contas excluídas.
- Com Sidekiq, as filas guardam `chat_id` e o texto das mensagens enquanto não são enviadas.

## Desenvolvimento

Requer Ruby 3.4 e um Postgres acessível. O app de teste lê as variáveis
`DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_USERNAME` e `DATABASE_PASSWORD`.

```sh
bundle install
bundle exec rake test_app   # gera spec/decidim_dummy_app
bundle exec rspec
bundle exec rubocop
```

Specs não fazem chamadas reais à API do Telegram (WebMock bloqueia a rede).
Os updates de exemplo ficam em `spec/fixtures/updates/` (ver o README dessa pasta).

## Licença

AGPL-3.0-or-later. Veja `LICENSE-AGPLv3.txt`.
