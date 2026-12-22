# Monei

A fast, private, offline-first personal expense manager for Android, built with Flutter.
Track income, expenses and transfers across accounts, see where the money goes each
month, and log entries by voice in Bangla or English. No account, no server, no ads —
your data stays on your phone.

## Features

### Everyday logging
- Income, expense and transfer entries with category, account, date and time
- Default account pre-selected on every new entry — log in seconds
- Quick description chips you define yourself (Food, Rickshaw, Groceries…),
  one tap fills the description and its category
- Voice entry: speak in Bangla or English, review a prefilled confirm screen,
  save only when you tap Save — nothing is ever auto-saved
- Multiple entries from one spoken sentence, with Save all
- Voice understands amounts, categories, accounts and date/time phrases
- Delete confirmation toggle, so a stray tap never wipes an entry

### Accounts and categories
- Multiple accounts (Cash, bKash, bank…) with live balances
- Account detail with all-time income, expense and category summary
- Custom categories with 81 built-in icons
- Drag to reorder accounts and categories — order persists
- Hide-balances eye toggle for privacy in public

### Statistics
- Monthly statistics with income/expense totals
- Donut chart of spending by category, tap a category to drill in
- Daily totals and transaction history grouped by day

### Money formatting done right
- Bangladeshi taka (Tk) formatting with lakh grouping (1,00,000)
- No decimals unless the amount is fractional
- BDT, USD and JPY currency options
- Negative balances shown clearly, in the right place on every screen

### Backup and data safety
- Local database on-device (Isar), no cloud, no tracking
- Manual backup and restore from file (.isar)
- JSON full backup export/import beside .isar: accounts, income/expense categories, transactions, transfers and budgets preserved exactly, with strict validation so corrupt files are rejected without touching existing data
- Automatic daily backup at 11:55 PM to a local folder, with on/off toggle
- Backups are never auto-deleted

### Voice API, your keys, your choice
- Bring your own API key: Gemini, OpenAI, Grok, OpenRouter, Groq or any
  OpenAI-compatible provider
- Ordered multi-profile list with automatic switch on quota or error
- Sensible defaults and auto-repair of common configuration mistakes,
  with the server's real error message shown when something fails

### Home-screen widget
- Quick mic, Add expense, Add income, Food and Rickshaw shortcuts
- No balance shown on the widget, for privacy

### Design
- AMOLED black and blue theme, light theme included
- Custom heading font support with in-app font import and reset
- Instant save, delete and reorder — synchronous writes, no waiting
- Small, optimised arm64 release build

## Version history highlights
- Monei v1.0.0: new name, original icon, redesigned interactive starting page, JSON full backup
- Voice entry with Bangla/English parsing and confirm-before-save
- Voice API with multi-profile failover (Gemini default)
- Home-screen quick-entry widget
- Monthly Statistics, donut chart and category drill-down
- Quick chips carrying category, default account, persistent reorder
- Daily 11:55 PM auto-backup, hide balances, delete confirmation

## Releases
Every version is published as a GitHub Release with the APK attached,
so anyone can download and try the exact build.

## Tech
Flutter · Dart · Isar local database · Android (arm64, minSdk 24)

## Author
Mehrab Hossan Shawon — HRM student and campus PR lead, University of Chittagong.
