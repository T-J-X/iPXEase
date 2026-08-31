# W03 official-source review

Reviewed on 29 August 2026 in Europe/London. Sources were consulted for content-model decisions only. No vendor catalogue, deployment, email or production system was changed.

## Paddle pricing authority

- [Preview prices](https://developer.paddle.com/api-reference/pricing-preview/preview-prices), Paddle Developer: PricePreview returns localised line items and totals, including tax and discounts where applicable. Decision: the browser renders Paddle's formatted result and never calculates tax or trusts a browser-supplied amount.
- [Build a pricing page](https://developer.paddle.com/build/checkout/build-pricing-page), Paddle Developer: localised pricing may be previewed before checkout. Decision: GBP source values remain fallback planning anchors; live local totals come from Paddle.

Catalogue product IDs, price IDs and the tax category were not available. Both environments therefore retain explicit null IDs and configuration-key placeholders. No Paddle write was attempted.

## Search and structured data

- [Software app structured data](https://developers.google.com/search/docs/appearance/structured-data/software-app), Google Search Central: software-app rich-result eligibility requires an offer price and either an aggregate rating or review. Decision: publish no `SoftwareApplication` rich-result markup while IPXEase has no approved public release, live offer, rating or review.
- [Product structured data](https://developers.google.com/search/docs/appearance/structured-data/product-snippet), Google Search Central: product results depend on accurate product and commercial data. Decision: publish no `Product`, `Offer`, rating or review markup before the catalogue and release gates pass.
- [FAQ structured data](https://developers.google.com/search/docs/appearance/structured-data/faqpage), Google Search Central: FAQ rich results are limited to well-known authoritative government and health sites. Decision: visible IPXEase FAQs do not emit `FAQPage` markup.
- [WebSite](https://schema.org/WebSite), Schema.org: a minimal site identity can be represented without product, offer or rating claims. Decision: `WebSite` is the only enabled JSON-LD source at P0.

## Legal starting points

- [Online and distance selling](https://www.gov.uk/online-and-distance-selling-for-businesses), GOV.UK: online sellers have pre-contract information, cancellation and fulfilment obligations. Decision: checkout remains disabled and legal files remain labelled draft pending a named qualified reviewer.
- [UK GDPR guidance and resources](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/), Information Commissioner's Office: privacy information depends on verified processing purposes, data, retention, rights and parties. Decision: keep a registry and review checklist rather than inventing a privacy notice before production data flows are settled.

These are research starting points, not legal advice or an approval record.
