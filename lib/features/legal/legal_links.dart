import 'package:flutter/material.dart';

/// Every page of the Fyleon site on DD Tech Labs Hub. One place, so a link is changed once.
class LegalLinks {
  LegalLinks._();

  static const company = 'DD Tech Labs Hub';
  static const home = 'https://dd-tech-labs-hub.vercel.app/';
  static const product = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/index.html';
  static const privacy = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/privacy-policy.html';
  static const terms = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/terms-of-service.html';
  static const disclaimer = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/disclaimer.html';
  static const permissions = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/permissions.html';
  static const dataSafety = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/data-safety.html';
  static const advertising = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/advertising-disclosure.html';
  static const children = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/childrens-privacy.html';
  static const copyright = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/copyright-dmca.html';
  static const security = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/security.html';
  static const refund = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/refund-policy.html';
  static const cookies = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/cookie-policy.html';
  static const faq = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/faq.html';
  static const contact = 'https://dd-tech-labs-hub.vercel.app/products/Fyleon/contact.html';

  /// The three documents the user must accept on the first start.
  static const mustRead = <LegalLink>[
    LegalLink('Terms of Service', 'The rules for using Fyleon', terms, Icons.gavel_rounded),
    LegalLink('Privacy Policy', 'What Fyleon does with your data', privacy, Icons.privacy_tip_rounded),
    LegalLink('Disclaimer', 'Limits of what Fyleon promises', disclaimer, Icons.report_gmailerrorred_rounded),
  ];

  static const groups = <LegalGroup>[
    LegalGroup('Legal', [
      LegalLink('Terms of Service', 'The rules for using Fyleon', terms, Icons.gavel_rounded),
      LegalLink('Privacy Policy', 'What Fyleon does with your data', privacy, Icons.privacy_tip_rounded),
      LegalLink('Disclaimer', 'Limits of what Fyleon promises', disclaimer, Icons.report_gmailerrorred_rounded),
      LegalLink('Advertising disclosure', 'How ads work in Fyleon', advertising, Icons.campaign_rounded),
      LegalLink("Children's privacy", 'Fyleon and children', children, Icons.child_care_rounded),
      LegalLink('Copyright & DMCA', 'Report a copyright problem', copyright, Icons.copyright_rounded),
      LegalLink('Billing & refunds', 'Purchases and refunds', refund, Icons.receipt_long_rounded),
      LegalLink('Cookie policy', 'Cookies on the website', cookies, Icons.cookie_outlined),
    ]),
    LegalGroup('Your data and safety', [
      LegalLink('Permissions', 'Why Fyleon asks for each permission', permissions, Icons.verified_user_rounded),
      LegalLink('Data safety', 'What data is collected and shared', dataSafety, Icons.shield_rounded),
      LegalLink('Security', 'How Fyleon protects you', security, Icons.lock_rounded),
    ]),
    LegalGroup('Help', [
      LegalLink('FAQ', 'Questions and answers', faq, Icons.help_outline_rounded),
      LegalLink('Contact us', 'Write to $company', contact, Icons.mail_outline_rounded),
    ]),
    LegalGroup('Website', [
      LegalLink('Fyleon website', 'Everything about Fyleon', product, Icons.public_rounded),
      LegalLink(company, 'The team behind Fyleon', home, Icons.business_rounded),
    ]),
  ];

  /// All links as a flat list (used by the tests: every link must be https on our site).
  static List<LegalLink> get all => [for (final g in groups) ...g.links];
}

class LegalLink {
  const LegalLink(this.title, this.subtitle, this.url, this.icon);

  final String title;
  final String subtitle;
  final String url;
  final IconData icon;
}

class LegalGroup {
  const LegalGroup(this.title, this.links);

  final String title;
  final List<LegalLink> links;
}
