import { AUDIT_REDACTED, DEFAULT_REDACTED_KEYS, DEFAULT_URL_KEYS, redactAuditInput } from './redactAuditInput';

describe('redactAuditInput', () => {
  it('masks the sensitive keys at any level, case insensitive, and keeps the others', () => {
    const input = {
      name: 'my trigger',
      Password: 'pw',
      actions: [{ content: { token: 'bot-token', chatId: 123 } }, { content: { headers: { Authorization: 'Bearer x' }, method: 'POST' } }],
      nothing: null,
    };

    expect(redactAuditInput(input)).toEqual({
      name: 'my trigger',
      Password: AUDIT_REDACTED,
      actions: [{ content: { token: AUDIT_REDACTED, chatId: 123 } }, { content: { headers: AUDIT_REDACTED, method: 'POST' } }],
      nothing: null,
    });
  });

  it('does not mutate the input', () => {
    const input = { content: { token: 'bot-token' } };

    redactAuditInput(input);

    expect(input).toEqual({ content: { token: 'bot-token' } });
  });

  it('replaces the default keys with the given ones, case insensitive', () => {
    expect(redactAuditInput({ apiKey: 'k', APIKEY: 'k', token: 't' }, { redactedKeys: ['apiKey'] })).toEqual({
      apiKey: AUDIT_REDACTED,
      APIKEY: AUDIT_REDACTED,
      token: 't',
    });
  });

  it('extends the default keys when they are spread', () => {
    expect(redactAuditInput({ apiKey: 'k', token: 't', id: 1 }, { redactedKeys: [...DEFAULT_REDACTED_KEYS, 'apiKey'] })).toEqual({
      apiKey: AUDIT_REDACTED,
      token: AUDIT_REDACTED,
      id: 1,
    });
  });

  it('uses the given url keys and redacted value', () => {
    const input = { webhookUrl: 'https://u:p@h.com/p?k=1', url: 'https://h.com/p?k=1', token: 't' };

    expect(redactAuditInput(input, { urlKeys: [...DEFAULT_URL_KEYS, 'webhookUrl'], redactedValue: '[hidden]' })).toEqual({
      webhookUrl: 'https://[hidden]@h.com/p?[hidden]',
      url: 'https://h.com/p?[hidden]',
      token: '[hidden]',
    });
    expect(redactAuditInput(input, { urlKeys: [] })).toEqual({ ...input, token: AUDIT_REDACTED });
  });

  it('removes credentials, query string and fragment of the urls', () => {
    expect(redactAuditInput({ url: 'https://h.com/p?apikey=1#f', nested: { uri: 'amqp://user:pass@host:5672/vh' } })).toEqual({
      url: `https://h.com/p?${AUDIT_REDACTED}`,
      nested: { uri: `amqp://${AUDIT_REDACTED}@host:5672/vh` },
    });
    expect(redactAuditInput({ url: '/relative/path' })).toEqual({ url: '/relative/path' });
  });

  it.each([
    ['/callback?token=secret#fragment', '/callback?***'],
    ['/callback#access_token=secret', '/callback'],
    ['callback?token=secret', 'callback?***'],
    ['?token=secret', '?***'],
    ['//user:pass@h.com/p?token=secret#fragment', '//***@h.com/p?***'],
    ['//h.com/p', '//h.com/p'],
    ['/users/me@h.com?token=secret', '/users/me@h.com?***'],
    ['https://user:pass@h.com/p#line1\nline2', 'https://***@h.com/p'],
    ['', ''],
  ])('redacts the url %j', (url, expected) => {
    expect(redactAuditInput({ url })).toEqual({ url: expected });
  });

  it('keeps the dates', () => {
    const date = new Date();

    expect(redactAuditInput({ from: date })).toEqual({ from: date });
  });

  it('returns an empty map for an input that is not an object', () => {
    expect(redactAuditInput(undefined)).toEqual({});
    expect(redactAuditInput(null)).toEqual({});
    expect(redactAuditInput('x')).toEqual({});
  });
});
