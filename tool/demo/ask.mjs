import { createInterface } from 'node:readline/promises';
import { Writable } from 'node:stream';

// Asks for a password without showing what is typed. Call close() at the end.
export function hiddenPrompt() {
  const hidden = new Writable({ write: (chunk, encoding, done) => done() });
  const prompt = createInterface({ input: process.stdin, output: hidden, terminal: true });
  prompt.on('SIGINT', () => process.exit(1));
  return {
    async ask(question) {
      process.stdout.write(question);
      const answer = await prompt.question('');
      process.stdout.write('\n');
      return answer;
    },
    close: () => prompt.close(),
  };
}
