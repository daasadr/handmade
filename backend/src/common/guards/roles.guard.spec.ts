import { ExecutionContext, ForbiddenException } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { RolesGuard } from './roles.guard';
import { Roles } from '../decorators/roles.decorator';
import { AdminController } from '../../admin/admin.controller';
import { BlogController } from '../../blog/blog.controller';
import { UserRole } from '../../users/user.entity';

// sanitize-html táhne ESM balíček, který jest neumí načíst; guard ho nepotřebuje.
jest.mock('sanitize-html', () => jest.fn());

// Kontext skládáme ze SKUTEČNÝCH controllerů: chyba byla v tom, kde @Roles
// visí (na třídě), a to by vymyšlený controller v testu neohlídal.
function contextFor(cls: any, handler: any, role?: UserRole): ExecutionContext {
  return {
    getClass: () => cls,
    getHandler: () => handler,
    switchToHttp: () => ({
      getRequest: () => ({ user: role ? { role } : undefined }),
    }),
  } as unknown as ExecutionContext;
}

function handlersOf(cls: any): [string, any][] {
  return Object.getOwnPropertyNames(cls.prototype)
    .filter((name) => name !== 'constructor')
    .map((name) => [name, cls.prototype[name]]);
}

describe('RolesGuard', () => {
  const guard = new RolesGuard(new Reflector());

  describe.each([
    ['AdminController', AdminController],
    ['BlogController', BlogController],
  ])('%s má @Roles na třídě', (_name, cls) => {
    it.each(handlersOf(cls))('%s nepustí běžného výrobce', (_m, handler) => {
      expect(() =>
        guard.canActivate(contextFor(cls, handler, UserRole.MAKER)),
      ).toThrow(ForbiddenException);
    });

    it.each(handlersOf(cls))('%s pustí admina', (_m, handler) => {
      expect(guard.canActivate(contextFor(cls, handler, UserRole.ADMIN))).toBe(
        true,
      );
    });
  });

  it('nepustí požadavek bez uživatele', () => {
    expect(() =>
      guard.canActivate(
        contextFor(AdminController, AdminController.prototype.getUsers),
      ),
    ).toThrow(ForbiddenException);
  });

  it('respektuje @Roles na metodě', () => {
    class MethodLevel {
      @Roles(UserRole.ADMIN)
      secret() {}
    }
    const handler = MethodLevel.prototype.secret;
    expect(() =>
      guard.canActivate(contextFor(MethodLevel, handler, UserRole.MAKER)),
    ).toThrow(ForbiddenException);
  });

  it('bez @Roles pustí každého přihlášeného', () => {
    class Open {
      hello() {}
    }
    expect(
      guard.canActivate(contextFor(Open, Open.prototype.hello, UserRole.MAKER)),
    ).toBe(true);
  });
});
