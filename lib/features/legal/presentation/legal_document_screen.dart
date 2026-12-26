import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_info.dart';

class _LegalSection {
  const _LegalSection({required this.title, required this.paragraphs});

  final String title;
  final List<String> paragraphs;
}

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _sections = <_LegalSection>[
    _LegalSection(
      title: '1. Dados coletados',
      paragraphs: [
        '• Dados de conta: nome, endereço de e-mail e identificador único (UID) fornecidos no cadastro por e-mail/senha ou via Login com Google (Firebase Authentication).',
        '• Dados financeiros inseridos por você: despesas pessoais, gastos fixos, entradas extras, formas de pagamento, categorias, salários, quitações mensais e despesas compartilhadas em grupos.',
        '• Comprovantes (recibos): imagens ou PDFs anexados opcionalmente às despesas.',
        '• Localização (opcional): coordenadas e endereço da compra apenas quando você escolhe registrar ou buscar o local da despesa (GPS do dispositivo e OpenStreetMap/Nominatim).',
      ],
    ),
    _LegalSection(
      title: '2. Proteção por Criptografia (Cofre)',
      paragraphs: [
        'Os seus registros financeiros pessoais e novos comprovantes anexados são criptografados no próprio dispositivo com AES-256-GCM antes de serem sincronizados na nuvem.',
        'A chave do seu Cofre permanece sob seu controle (no dispositivo, no seu Google Drive privado ou protegida pela sua senha/código de recuperação). Grupos também podem utilizar criptografia ponta a ponta com chave compartilhada apenas entre os participantes.',
      ],
    ),
    _LegalSection(
      title: '3. Uso da API do Google Drive',
      paragraphs: [
        'Quando você ativa o backup ou o desbloqueio pelo Google Drive, o ContaCerta solicita acesso exclusivamente ao escopo restrito drive.appdata (pasta oculta exclusiva do aplicativo).',
        'O ContaCerta não lê, lista, modifica ou exclui nenhum outro arquivo, foto ou pasta do seu Google Drive, seguindo integralmente a Política de Dados do Usuário dos Serviços de API do Google (Limited Use).',
      ],
    ),
    _LegalSection(
      title: '4. Compartilhamento e infraestrutura',
      paragraphs: [
        'Não vendemos, alugamos ou compartilhamos seus dados pessoais com terceiros para fins publicitários. Os dados são processados apenas pela infraestrutura necessária ao funcionamento do serviço (Firebase Authentication, Cloud Firestore e armazenamento de recibos).',
      ],
    ),
    _LegalSection(
      title: '5. Seus direitos e exclusão de dados (LGPD)',
      paragraphs: [
        'Em conformidade com a LGPD (Lei nº 13.709/2018), você pode consultar, editar, exportar (via backup) ou excluir suas despesas e sua conta a qualquer momento diretamente nas configurações do aplicativo.',
      ],
    ),
    _LegalSection(
      title: '6. Contato',
      paragraphs: [
        'Em caso de dúvidas sobre privacidade ou solicitações relacionadas aos seus dados, entre em contato pelo e-mail: emmanuelcdasilva@gmail.com.',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return const _LegalDocumentScaffold(
      title: 'Política de Privacidade',
      updatedAt: 'Última atualização: dezembro de 2026',
      intro:
          'Esta Política de Privacidade descreve como o aplicativo ContaCerta '
          'coleta, utiliza, protege e armazena os dados dos seus usuários.',
      sections: _sections,
      otherLabel: 'Ver Termos de Uso',
      otherRoute: '/terms',
    );
  }
}

class TermsOfServiceScreen extends StatelessWidget {
  const TermsOfServiceScreen({super.key});

  static const _sections = <_LegalSection>[
    _LegalSection(
      title: '1. Finalidade do aplicativo',
      paragraphs: [
        'O ContaCerta é uma ferramenta de organização financeira pessoal e divisão de despesas em grupo. Ele não realiza transações bancárias, transferências financeiras, concessão de crédito ou consultoria financeira/contábil.',
      ],
    ),
    _LegalSection(
      title: '2. Conta de acesso e Cofre de criptografia',
      paragraphs: [
        '• Você é responsável pela confidencialidade da sua conta de acesso (e-mail/senha ou conta Google).',
        '• Como os dados pessoais são criptografados com chave exclusiva do seu Cofre, você é responsável por manter seu backup no Google Drive, sua Senha do Cofre ou seu Código de Recuperação em local seguro.',
        '• A equipe do ContaCerta não possui acesso à sua chave de criptografia e não consegue recuperar dados criptografados caso todas as formas de recuperação sejam perdidas.',
      ],
    ),
    _LegalSection(
      title: '3. Grupos e despesas compartilhadas',
      paragraphs: [
        'Os valores, divisões e quitações registrados em grupos refletem exclusivamente as informações lançadas pelos participantes. O ContaCerta não intermedia cobranças ou pagamentos reais entre membros.',
      ],
    ),
    _LegalSection(
      title: '4. Uso adequado',
      paragraphs: [
        'Você concorda em utilizar o aplicativo apenas para fins lícitos, não tentando explorar falhas de segurança, sobrecarregar servidores ou acessar contas e grupos sem autorização.',
      ],
    ),
    _LegalSection(
      title: '5. Disponibilidade e alterações',
      paragraphs: [
        'O aplicativo é fornecido "como está", podendo receber atualizações e manutenções periódicas. Recomendamos manter o backup ativado no Google Drive. Estes termos podem ser atualizados a qualquer momento, mantendo a data da última revisão visível nesta página.',
      ],
    ),
    _LegalSection(
      title: '6. Contato',
      paragraphs: [
        'Para suporte ou dúvidas sobre estes Termos de Uso, entre em contato pelo e-mail: emmanuelcdasilva@gmail.com.',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return const _LegalDocumentScaffold(
      title: 'Termos de Uso',
      updatedAt: 'Última atualização: dezembro de 2026',
      intro:
          'Ao acessar ou utilizar o aplicativo ContaCerta (Web ou celular), '
          'você concorda com os Termos de Uso descritos abaixo.',
      sections: _sections,
      otherLabel: 'Ver Política de Privacidade',
      otherRoute: '/privacy',
    );
  }
}

class _LegalDocumentScaffold extends StatelessWidget {
  const _LegalDocumentScaffold({
    required this.title,
    required this.updatedAt,
    required this.intro,
    required this.sections,
    required this.otherLabel,
    required this.otherRoute,
  });

  final String title;
  final String updatedAt;
  final String intro;
  final List<_LegalSection> sections;
  final String otherLabel;
  final String otherRoute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canPop = context.canPop();

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Voltar',
          onPressed: () {
            if (canPop) {
              context.pop();
            } else {
              context.go('/login');
            }
          },
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        AppInfo.iconAssetPath,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppInfo.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            updatedAt,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(intro, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 16),
                for (final section in sections) ...[
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (var i = 0; i < section.paragraphs.length; i++) ...[
                            if (i > 0) const SizedBox(height: 6),
                            Text(
                              section.paragraphs[i],
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => context.go(otherRoute),
                      child: Text(otherLabel),
                    ),
                    TextButton(
                      onPressed: () {
                        if (canPop) {
                          context.pop();
                        } else {
                          context.go('/login');
                        }
                      },
                      child: const Text('Voltar ao login'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
