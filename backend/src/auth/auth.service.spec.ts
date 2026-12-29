import { UnauthorizedException } from '@nestjs/common';
import { AuthService } from './auth.service';

function setup(existing: any) {
  const repo = {
    findOne: jest.fn(({ where }: any) =>
      Promise.resolve(
        existing &&
          Object.entries(where).every(([k, v]) => existing[k] === v)
          ? existing
          : null,
      ),
    ),
    create: jest.fn((u: any) => ({ id: 'new', ...u })),
    save: jest.fn((u: any) => Promise.resolve(u)),
  };
  const jwt = { sign: jest.fn(() => 'jwt') };
  const service = new AuthService(repo as any, jwt as any, {} as any);
  return { service, repo };
}

describe('AuthService.loginOrRegisterWithGoogle', () => {
  it('zahodí heslo účtu, jehož e-mail nikdo nepotvrdil (cizí předregistrace)', async () => {
    const user: any = {
      id: 'u1',
      email: 'obet@example.com',
      passwordHash: 'hash-utocnika',
      emailVerified: false,
    };
    const { service, repo } = setup(user);

    await service.loginOrRegisterWithGoogle('g1', 'obet@example.com', true);

    const saved = repo.save.mock.calls[0][0];
    // Přesně null: undefined TypeORM při save() přeskočí a heslo by v DB zůstalo.
    expect(saved.passwordHash).toBeNull();
    expect(saved.emailVerified).toBe(true);
    expect(saved.googleId).toBe('g1');
  });

  it('ponechá heslo majiteli, který si e-mail už potvrdil', async () => {
    const { service, repo } = setup({
      id: 'u1',
      email: 'majitel@example.com',
      passwordHash: 'hash-majitele',
      emailVerified: true,
    });

    await service.loginOrRegisterWithGoogle('g1', 'majitel@example.com', true);

    const saved = repo.save.mock.calls[0][0];
    expect(saved.passwordHash).toBe('hash-majitele');
    expect(saved.googleId).toBe('g1');
  });

  it('nepropojí ani nezaloží účet, když Google e-mail neověřil', async () => {
    const { service, repo } = setup({
      id: 'u1',
      email: 'obet@example.com',
      passwordHash: 'hash',
      emailVerified: true,
    });

    await expect(
      service.loginOrRegisterWithGoogle('g-cizi', 'obet@example.com', false),
    ).rejects.toThrow(UnauthorizedException);
    await expect(
      service.loginOrRegisterWithGoogle('g-cizi', 'novy@example.com', false),
    ).rejects.toThrow(UnauthorizedException);
    expect(repo.save).not.toHaveBeenCalled();
  });

  it('už propojený účet přihlásí podle Google ID', async () => {
    const { service, repo } = setup({
      id: 'u1',
      email: 'a@example.com',
      googleId: 'g1',
      emailVerified: true,
    });

    const result = await service.loginOrRegisterWithGoogle('g1', '', false);

    expect(result.user.id).toBe('u1');
    expect(repo.save).not.toHaveBeenCalled();
  });
});
