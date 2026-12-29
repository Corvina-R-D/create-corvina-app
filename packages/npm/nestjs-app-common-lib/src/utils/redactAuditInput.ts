/** default value that replaces the sensitive ones in an audited input */
export const AUDIT_REDACTED = '***';

/** default keys whose value is masked */
export const DEFAULT_REDACTED_KEYS: readonly string[] = ['token', 'password', 'secret', 'headers', 'authorization'];

/** default keys whose string value is masked as a URL */
export const DEFAULT_URL_KEYS: readonly string[] = ['url', 'uri'];

export interface IAuditableInputMap {
  [key: string]: any;
}

/** Each option replaces its default: spread the default to extend it, e.g. `[...DEFAULT_REDACTED_KEYS, 'apiKey']`. */
export interface IRedactAuditInputOptions {
  /** value that replaces the sensitive ones, default `AUDIT_REDACTED` */
  redactedValue?: string;
  /** keys whose value is masked (exact match, case insensitive), default `DEFAULT_REDACTED_KEYS` */
  redactedKeys?: readonly string[];
  /** keys whose string value is masked as a URL (exact match, case insensitive), default `DEFAULT_URL_KEYS` */
  urlKeys?: readonly string[];
}

interface IRedactRules {
  redactedValue: string;
  redactedKeys: Set<string>;
  urlKeys: Set<string>;
}

const toKeySet = (keys: readonly string[]): Set<string> => new Set(keys.map((key) => key.toLowerCase()));

/** optional `scheme://` or `//` with its credentials, then path, query string and fragment: it matches any string, on more lines too */
const URL_PATTERN = /^(?:((?:[a-z][a-z0-9+.-]*:)?\/\/)([^/?#]*@)?)?([^?#]*)(\?[^#]*)?(#[\s\S]*)?$/i;

/**
 * Masks the credentials and the query string of a URL and removes its fragment: `https://user:pw@host/p?token=x#f` gives
 * `https://***@host/p?***`. The URL can also be protocol-relative (`//user:pw@host/p`) or relative (`/p?token=x`).
 */
const redactUrl = (value: string, redactedValue: string): string =>
  value.replace(
    URL_PATTERN,
    (_, prefix: string | undefined, userInfo: string | undefined, rest: string, query: string | undefined) =>
      `${prefix ?? ''}${userInfo ? `${redactedValue}@` : ''}${rest}${query ? `?${redactedValue}` : ''}`
  );

const redactValue = (value: unknown, rules: IRedactRules): unknown => {
  if (Array.isArray(value)) {
    return value.map((item) => redactValue(item, rules));
  }
  // a Date has no enumerable properties: copied as an object it would be audited as {}
  if (!value || typeof value !== 'object' || value instanceof Date) {
    return value;
  }
  return Object.fromEntries(
    Object.entries(value).map(([key, item]) => {
      const lowerKey = key.toLowerCase();
      if (rules.redactedKeys.has(lowerKey)) {
        return [key, rules.redactedValue];
      }
      if (rules.urlKeys.has(lowerKey) && typeof item === 'string') {
        return [key, redactUrl(item, rules.redactedValue)];
      }
      return [key, redactValue(item, rules)];
    })
  );
};

/**
 * Returns a deep copy of the given input suitable to be audited: the values of the `redactedKeys` (by default token, password,
 * secret, headers, authorization) are masked, and the strings of the `urlKeys` (by default url, uri) lose their credentials,
 * query string and fragment. An input that is not an object gives an empty map.
 */
export function redactAuditInput(
  input: unknown,
  { redactedValue = AUDIT_REDACTED, redactedKeys = DEFAULT_REDACTED_KEYS, urlKeys = DEFAULT_URL_KEYS }: IRedactAuditInputOptions = {}
): IAuditableInputMap {
  if (!input || typeof input !== 'object') {
    return {};
  }
  return redactValue(input, { redactedValue, redactedKeys: toKeySet(redactedKeys), urlKeys: toKeySet(urlKeys) }) as IAuditableInputMap;
}
