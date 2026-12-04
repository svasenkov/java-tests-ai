# Доступ к контуру: сервисы и учётные данные

Настоящие секреты хранятся вне репозитория: `~/.config/qa-guru/credentials.yaml` по умолчанию
(другой путь задаётся через `QAGURU_CREDENTIALS` или `--config`). В репозитории есть только
[docs/access/credentials.example.yaml](../../docs/access/credentials.example.yaml) — публичный образец.
Не копируйте заполненный файл в репозиторий, не выводите его и не вставляйте значения в отчёты, код или чат.

Для работы в браузере входите через auth.qa.guru. Sonar, Jira и Confluence используют SAML, Grafana — `generic_oauth`. Студентам обычно доступна роль Viewer в папке Load.
Сессия в браузере не даёт агенту доступ к API. Не передавайте ему пароль SSO или cookie.

| Сервис | Адрес | Как проходит авторизация | Что подтверждает проверка |
|---|---|---|---|
| SSO | https://auth.qa.guru | realm `qaguru`, без пароля | Доступен OIDC discovery; вход в аккаунт не проверяется |
| GitHub | https://github.com | `gh auth login` или PAT из настроек разработчика | Активна сессия CLI или API `/user` вернул пользователя |
| Jenkins | https://jenkins.qa.guru | Логин и API-токен из `/me/configure` | Можно читать `/api/json`; право запуска не проверяется |
| Selenoid | https://selenoid.qa.guru/wd/hub | `handle:selenoidToken` | Доступен `/status` хаба; публичный HTTP 200 оставляет токен NOT_VERIFIED |
| GitLab | https://gitlab.qa.guru | Личный PAT из профиля с правом `api` | `/api/v4/user` возвращает логин |
| TestOps | https://allure.qa.guru | API-токен из профиля и ID выданного проекта | После обмена токена доступен список запусков этого проекта |
| Sonar | https://sonar.qa.guru | `SONAR_TOKEN` из My Account > Security (Bearer) | `/api/authentication/validate` возвращает `valid: true`; анализ не запускается |
| Grafana | https://grafana.qa.guru | Токен сервисной учётной записи (Bearer), только если его выдал оператор | `/api/folders` возвращает список; без `grafana.token` — SKIP |
| Jira | https://jira.qa.guru | Basic: логин и отдельно выданный машинный пароль | `/rest/api/2/myself` возвращает ваш логин |
| Confluence | https://confluence.qa.guru | Basic: логин и отдельно выданный машинный пароль | `/rest/api/user/current` возвращает ваш логин, а не анонимного пользователя |

Схемы на https://drawio.qa.guru/pub/ открыты для чтения. Редактор доступен сотрудникам; машинный доступ студенту не нужен.
Задайте `selenoidToken` в кабинете auth.qa.guru: от 20 символов, без пробелов. Для отзыва удалите атрибут.
Передавайте `SELENOID_REMOTE_URL` (WebDriver) или `SELENOID_WS_URL` (Playwright) через секретные переменные окружения, а не через файлы проекта.
Для Jira и Confluence используйте только отдельно выданный резервный пароль и только там, где разрешён Basic.
Если Basic запрещён, отметьте ограничение и обратитесь к тому, кто выдал доступ. Не подставляйте пароль SSO или администратора.

## Проверка доступа

`sh tools/init-access-config.sh` создаёт внешний файл и не перезаписывает существующий. Оставьте в нём только нужные секции.
Выполните `sh tools/check-access.sh`. Для проверки API Sonar, Grafana, Jira и Confluence нужен стандартный JSON-парсер Python 3, только если указаны данные для входа.
Запишите PASS, FAIL, SKIP или NOT_VERIFIED. Пропущенная проверка API ничего не говорит о входе в браузере.
Переменные окружения: `JENKINS_*`, `GITLAB_*`, `ALLURE_*`, `GH_TOKEN`, `SELENOID_REMOTE_URL`, `SELENOID_WS_URL`,
`SONAR_HOST_URL`, `SONAR_TOKEN`, `GRAFANA_URL`, `GRAFANA_TOKEN`, `JIRA_BASE_URL`, `JIRA_USER`, `JIRA_PASSWORD`,
`CONFLUENCE_BASE_URL`, `CONFLUENCE_USER`, `CONFLUENCE_PASSWORD`. Пустые поля не экспортируются.
Используйте `--export` только через `eval "$(sh tools/check-access.sh --export)"` в доверенной оболочке с выключенной трассировкой: вывод содержит секреты.
