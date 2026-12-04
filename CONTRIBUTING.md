# Contributing

Thank you for helping. Bug reports, vendor quirks you have run into, corrections to the Chinese and Japanese text and new provider integrations are all welcome.

## Setup

```sh
git clone <your fork>
cd taiwan_payments
bundle install
bundle exec rake # specs and lint
```

Ruby 3.2 or newer. To run the suite against a particular Rails release:

```sh
RAILS_VERSION=7.2 bundle update railties
RAILS_VERSION=7.2 bundle exec rspec
```

## Specs

Specs are the product here. A change is not finished until it has them.

- Line and branch coverage are both at 100%. Please keep them there.
- Prefer a recorded vendor response over a hand-written one. Fixtures under `spec/fixtures` are real responses from ECPay's stage environment.
- `TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox` runs the specs that call ECPay's stage environment. They use ECPay's public test merchants, so they need no secrets.

### Recording fixtures

- Record only with a vendor's public test keys or your own sandbox keys. **Never commit a response produced with production keys.**
- Remove anything personal before committing: IP addresses, real names, emails and phone numbers. Encrypted fixtures have to be decrypted, scrubbed and encrypted again. See `spec/fixtures/README.md`.

## The glossary

Vendor fields live in `lib/taiwan_payments/glossary/*.yml`, each with its Chinese name and a meaning in English and Japanese. After editing them, regenerate the docs:

```sh
bundle exec rake docs:glossary
```

A spec fails if the code sends or receives a field the glossary does not explain, or if the generated pages are stale.

## Documentation

- The READMEs' Ruby examples are executed by `spec/docs/readme_spec.rb`, including the values after `# =>`. If you change one README, change the other two. The spec compares their code.
- The README, the primer and the guide site exist in English, Traditional Chinese (`.zh-TW.md`) and Japanese (`.ja.md`). The other guides are English only.
- Corrections to Chinese and Japanese wording from native speakers are especially valuable.

## The guide site

The site under `site/` explains the vendors' APIs for any programming language. Build it and open `_site/index.html`:

```sh
bundle exec rake site:build
```

- **Pages** are Markdown under `site/content/<locale>/`, one file per page and language. English is the source. `spec/site/content_spec.rb` fails when a translation's headings, code, links or tables drift from the English page, so change all three languages together.
- **Code** never lives in a page. Every example is a file under `site/examples/` that a page pulls in with `{{example NAME}}`, and `spec/site/examples_spec.rb` runs each one and compares what it prints with the `.out` file beside it. An example in a new language needs the same treatment.
- **Tables** come from data: error codes from the gem's own tables plus `site/data/error_notes.zh-TW.yml`, libraries from `site/data/libraries.yml`, and the glossary from `site/data/glossary.yml`. Every entry needs English, Traditional Chinese and Japanese text.
- PHP, Node.js, Python and Go examples are skipped when the runtime is missing. CI installs them all and sets `GUIDE_SITE_REQUIRE_RUNTIMES=1`, which turns a skip into a failure.
- A library is listed when it is maintained, has a licence, and covers something a reader of the guide needs. Update the `checked` date in `site/data/libraries.yml` when you review the list.

## Style

- `bundle exec standardrb --fix` formats the code.
- Comments explain why, not what. If the code needs a comment to say what it does, rename things instead.
- No runtime dependencies. The gem uses only Ruby's standard library.
- Validate what a caller can plausibly get wrong, with a message naming both our argument and the vendor's field. Do not guard against things that cannot happen.
- Every error message has an English, a Chinese and a Japanese version. A spec fails if a file has one without the other.

## Adding a provider

Open an issue first so we can agree on the shape. A provider needs crypto verified against the vendor's published test vectors, fixtures recorded from its sandbox, a glossary table, `Testing` helpers and documentation.

## Releasing

For maintainers.

1. Set the version in `lib/taiwan_payments/version.rb`, and give the section in `CHANGELOG.md` its version and date.
2. Commit, tag and push: `git tag -a v0.3.0 -m "taiwan_payments 0.3.0"`, then `git push origin main v0.3.0`.
3. The Release workflow builds the gem from the tag and publishes it to RubyGems.org through [trusted publishing](https://guides.rubygems.org/trusted-publishing/). No API key is stored anywhere.

The tag has to match the version in `version.rb`.

## Security

Please do not open a public issue for a vulnerability. See [SECURITY.md](SECURITY.md).
