# Station server

A small [Cloudflare Worker](https://developers.cloudflare.com/workers/) that keeps the OpenAQ key out of the app. It also hosts the privacy policy at `/privacy`.

## Set up

1. Create a free account at <https://dash.cloudflare.com/sign-up>. No card is needed for the free plan.
2. Create a Worker named `physsense` from the "Hello World" template and deploy it.
3. Choose **Edit code**, replace everything with the contents of [worker.js](worker.js), and deploy.
4. In the Worker's **Settings > Variables and Secrets**, add a variable of type **Secret** named `OPENAQ_API_KEY` with the key as its value, and deploy.
5. In **Settings > Observability**, turn logs off and deploy. They are on by default and would store users' IP addresses, which the privacy policy says do not get stored.
6. Open `https://physsense.<your name>.workers.dev/v1/stations?lat=28.6&lon=77.2`. It should show a long list of stations.
7. Put the address, without anything after `workers.dev`, in `release.json`.

## Limits

| | Free allowance |
|---|---|
| Cloudflare | 100,000 requests a day. Beyond that, it answers with an error until midnight UTC |
| OpenAQ | 60 calls a minute and 2,000 an hour, for all users together |

A first look at a new place takes up to about 20 calls to OpenAQ. Answers are kept for 30 minutes, separately in each Cloudflare location, so people in the same city share them. When either limit is reached, the app shows modelled air quality instead.

Anyone can call the server, but it answers only the app's two questions and never shows the key.

OpenAQ's [terms](https://docs.openaq.org/about/terms) require naming OpenAQ and the original source, which the app does, and forbid services that copy OpenAQ's own.

## Change

Edit `worker.template.js` or `docs/PRIVACY_POLICY.md`, run `python3 tool/build_server.py`, and deploy the new `worker.js`.
