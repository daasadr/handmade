import {
  Injectable,
  ConflictException,
  UnauthorizedException,
  BadRequestException,
  ForbiddenException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { JwtService } from '@nestjs/jwt';
import * as bcrypt from 'bcrypt';
import { randomBytes } from 'crypto';
import { User } from '../users/user.entity';
import { RegisterDto } from './dto/register.dto';
import { LoginDto } from './dto/login.dto';
import { EmailService } from '../common/email/email.service';

@Injectable()
export class AuthService {
  constructor(
    @InjectRepository(User)
    private usersRepo: Repository<User>,
    private jwtService: JwtService,
    private emailService: EmailService,
  ) {}

  async register(dto: RegisterDto) {
    const existing = await this.usersRepo.findOne({ where: { email: dto.email } });
    if (existing) throw new ConflictException('Email již existuje');

    const passwordHash = await bcrypt.hash(dto.password, 12);
    const emailVerificationToken = randomBytes(32).toString('hex');

    const user = this.usersRepo.create({
      email: dto.email,
      passwordHash,
      emailVerificationToken,
    });
    await this.usersRepo.save(user);

    await this.emailService.sendVerificationEmail(dto.email, emailVerificationToken);

    return { message: 'Registrace proběhla úspěšně. Zkontrolujte svůj email.' };
  }

  async loginOrRegisterWithGoogle(
    googleId: string,
    email: string,
    googleEmailVerified: boolean,
  ) {
    let user = await this.usersRepo.findOne({ where: { googleId } });

    // Podle e-mailu smíme účet propojit nebo založit, jen když Google potvrdil,
    // že adresa patří přihlášenému. Jinak by šlo převzít cizí účet.
    if (!user && !googleEmailVerified) {
      throw new UnauthorizedException('Google tento e-mail neověřil');
    }

    if (!user && email) {
      user = await this.usersRepo.findOne({ where: { email } });
      if (user) {
        // Heslo u nepotvrzeného e-mailu mohl nastavit kdokoli (předregistrace na
        // cizí adresu); po propojení by s ním vstoupil do účtu majitele. Musí být
        // null, ne undefined: undefined TypeORM při save() přeskočí.
        if (!user.emailVerified) user.passwordHash = null;
        user.googleId = googleId;
        user.emailVerified = true;
        await this.usersRepo.save(user);
      }
    }

    if (!user) {
      user = this.usersRepo.create({ email, googleId, emailVerified: true });
      await this.usersRepo.save(user);
    }

    const token = this.jwtService.sign({ sub: user.id, email: user.email });
    return {
      access_token: token,
      user: {
        id: user.id,
        email: user.email,
        role: user.role,
        plan: user.plan,
        isFoundingMember: user.isFoundingMember,
        isVip: user.isVip,
        vipUntil: user.vipUntil,
        emailVerified: user.emailVerified,
      },
    };
  }

  async login(dto: LoginDto) {
    const user = await this.usersRepo.findOne({ where: { email: dto.email } });
    if (!user) throw new UnauthorizedException('Neplatné přihlašovací údaje');

    if (!user.passwordHash) {
      throw new UnauthorizedException('Tento účet používá přihlášení přes Google');
    }

    const valid = await bcrypt.compare(dto.password, user.passwordHash);
    if (!valid) throw new UnauthorizedException('Neplatné přihlašovací údaje');

    // Bez ověřeného e-mailu nepouštíme dál. 403 (ne 401) schválně: frontend na
    // 401 odhlašuje a přesměrovává na /login, takže by se tato hláška ztratila.
    // Google účty jsou ověřené automaticky (viz loginOrRegisterWithGoogle).
    if (!user.emailVerified) {
      throw new ForbiddenException(
        'Nejdřív potvrďte svůj e-mail — poslali jsme vám ověřovací odkaz. Po jeho potvrzení se můžete přihlásit.',
      );
    }

    const token = this.jwtService.sign({ sub: user.id, email: user.email });
    return {
      access_token: token,
      user: {
        id: user.id,
        email: user.email,
        role: user.role,
        plan: user.plan,
        isFoundingMember: user.isFoundingMember,
        isVip: user.isVip,
        vipUntil: user.vipUntil,
        emailVerified: user.emailVerified,
      },
    };
  }

  async verifyEmail(token: string) {
    const user = await this.usersRepo.findOne({
      where: { emailVerificationToken: token },
    });
    if (!user) throw new BadRequestException('Neplatný nebo expirovaný token');

    user.emailVerified = true;
    user.emailVerificationToken = undefined;
    await this.usersRepo.save(user);

    return { message: 'Email byl úspěšně ověřen.' };
  }

  async forgotPassword(email: string) {
    const user = await this.usersRepo.findOne({ where: { email } });
    // Vždy vracíme stejnou odpověď (ochrana před user enumeration)
    if (!user) return { message: 'Pokud účet existuje, byl odeslán reset e-mail.' };

    const token = randomBytes(32).toString('hex');
    user.passwordResetToken = token;
    user.passwordResetExpires = new Date(Date.now() + 3600 * 1000); // 1 hodina
    await this.usersRepo.save(user);

    await this.emailService.sendPasswordResetEmail(email, token);

    return { message: 'Pokud účet existuje, byl odeslán reset e-mail.' };
  }

  async resetPassword(token: string, newPassword: string) {
    const user = await this.usersRepo.findOne({
      where: { passwordResetToken: token },
    });
    if (!user || !user.passwordResetExpires || user.passwordResetExpires < new Date()) {
      throw new BadRequestException('Neplatný nebo expirovaný token');
    }

    user.passwordHash = await bcrypt.hash(newPassword, 12);
    user.passwordResetToken = undefined;
    user.passwordResetExpires = undefined;
    await this.usersRepo.save(user);

    return { message: 'Heslo bylo úspěšně změněno.' };
  }

  getMe(user: User) {
    return {
      id: user.id,
      email: user.email,
      role: user.role,
      plan: user.plan,
      isFoundingMember: user.isFoundingMember,
      isVip: user.isVip,
      vipUntil: user.vipUntil,
      emailVerified: user.emailVerified,
      aiUsageThisMonth: user.aiUsageThisMonth,
    };
  }
}
