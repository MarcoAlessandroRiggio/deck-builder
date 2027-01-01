// La Content-Security-Policy di `deck-builder-infra`, da tenere uguale: la usa il server locale, così gli errori si vedono
// subito, e fa parte della versione del sito, perché le pagine salvate dal service worker conservano quella con cui sono nate.
export const csp = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https://raw.githubusercontent.com; "
  + "connect-src 'self' https://discord.com https://api.sorcerytcg.com https://raw.githubusercontent.com "
  + "https://dynamodb.eu-central-1.amazonaws.com wss://qjhqapvn6vc6hntq64hbgrkif4.appsync-realtime-api.eu-central-1.amazonaws.com; "
  + "manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
