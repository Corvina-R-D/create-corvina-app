import { Writable } from 'stream';
import pino from 'pino';
import { getLoggerOptions } from './logger';

describe('Logger options', () => {
  function capture() {
    const lines: any[] = [];
    const stream = new Writable({
      write(chunk, _, callback) {
        lines.push(JSON.parse(chunk.toString()));
        callback();
      },
    });
    return { lines, logger: pino(getLoggerOptions(), stream) };
  }

  it('redacts the credentials in the headers of every log line', () => {
    const { lines, logger } = capture();

    logger.warn({ msg: '404: GET /missing', headers: { authorization: 'Bearer secret', cookie: 'session=secret', host: 'example.com' } });
    logger.info({ req: { headers: { 'proxy-authorization': 'Basic secret', 'x-api-key': 'secret', 'x-request-id': '1' } } }, 'request');
    const axiosError = Object.assign(new Error('Request failed'), {
      config: { headers: { Authorization: 'Bearer secret', 'X-Api-Key': 'secret' } },
      response: { status: 401, config: { headers: { Authorization: 'Bearer secret', 'Set-Cookie': 'secret' } } },
    });
    logger.error({ err: axiosError });
    logger.error(axiosError);

    expect(JSON.stringify(lines)).not.toContain('secret');
    expect(lines[0].headers).toEqual({ authorization: '[REDACTED]', cookie: '[REDACTED]', host: 'example.com' });
    expect(lines[1].req.headers).toEqual({ 'proxy-authorization': '[REDACTED]', 'x-api-key': '[REDACTED]', 'x-request-id': '1' });
    expect(lines[2].err.config.headers).toEqual({ Authorization: '[REDACTED]', 'X-Api-Key': '[REDACTED]' });
    expect(lines[2].err.response.status).toBe(401);
  });

  it('does not change the logged object', () => {
    const { logger } = capture();
    const headers = { authorization: 'Bearer secret' };

    logger.warn({ headers });

    expect(headers.authorization).toBe('Bearer secret');
  });

  it('logs the message and the stack of an error in err and error', () => {
    const lines: any[] = [];
    const stream = new Writable({
      write(chunk, _, callback) {
        lines.push(JSON.parse(chunk.toString()));
        callback();
      },
    });
    const logger = pino(getLoggerOptions(), stream);

    logger.warn({ msg: 'failed', error: new Error('boom') });
    logger.error({ err: new TypeError('bang') });

    expect(lines[0].error).toMatchObject({ type: 'Error', message: 'boom' });
    expect(lines[0].error.stack).toContain('Error: boom');
    expect(lines[1].err).toMatchObject({ type: 'TypeError', message: 'bang' });
  });
});
