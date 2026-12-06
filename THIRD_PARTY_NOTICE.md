# Third-Party Notices and Compliance Notes
Version 1.0 | Sources reviewed 6 December 2026

**NOT AN OFFICIAL MINECRAFT PRODUCT. NOT APPROVED BY OR ASSOCIATED WITH MOJANG OR MICROSOFT.**

## 1. Ownership and attribution
Minecraft and its proprietary software, assets and branding belong to their respective rights holders, including Mojang and Microsoft. The independent launcher author claims rights only in original launcher contributions. The descriptive reference to Minecraft Java Edition identifies compatibility, not affiliation. Use a distinctive primary product name, no official logos, and identify the publisher and a genuine contact method before public release.

The launcher is intended to download game files separately from authorized Mojang infrastructure (e.g., piston-meta.mojang.com and game URLs supplied by version metadata). Public availability of a download is not a grant of usage rights. No proprietary game files are licensed by LICENSE.md.

## 2. Runtime and dependencies
The described implementation obtains Eclipse Temurin Java separately from the launcher. Its exact distribution/version notices must accompany any redistribution. OpenJDK is generally GPLv2 with the Classpath Exception for designated components; other included components may carry different terms. Consult the actual archive's legal directory and notices.
- https://adoptium.net/
- https://openjdk.org/legal/gplv2+ce.html

Minecraft version-specific libraries and natives (for example LWJGL and other metadata-listed dependencies) retain their own licenses. This is not an exhaustive software bill of materials: enumerate the exact versions and transitive components before distributing any dependency. The launcher-only license is not applied to those files. Do not redistribute cached directories as part of the launcher.

## 3. Verified policy requirements
- Minecraft EULA, sections Account Terms, What you can and can't do, and Using mods: purchasers are permitted installation and gameplay; independently authored tools are contemplated subject to conditions; proprietary game redistribution is restricted; game downloads must be authorized and legacy Mojang accounts must migrate to continue using services.
  https://www.minecraft.net/en-us/eula
- Minecraft Usage Guidelines, Essential guidelines, Personal use, Commercial use, Naming and Servers and hosting: avoid misleading affiliation and unauthorized redistribution; community sharing may fall within their broad commercial-use definition even without payment; server access is limited to users with genuine purchased versions. Retain prominent non-affiliation notices.
  https://www.minecraft.net/en-us/usage-guidelines
- Microsoft Services Agreement, German version effective 30 September 2026, § 3(a)(vi) and § 8(b)(i): restrict intentional evasion of service access/use limitations and circumvention of technological protection measures. The Minecraft EULA incorporates this agreement. Whether a particular offline invocation meets the legal definition of circumvention requires a fact-specific assessment.
  https://www.microsoft.com/de-de/servicesagreement

## 4. German and EU law
- § 69c UrhG: the right holder controls reproduction, including reproduction necessary for loading and running software.
  https://www.gesetze-im-internet.de/urhg/__69c.html
- § 69d(1)-(3) UrhG: provides qualified rules for authorized use, necessary backups and studying program functionality through operations the user is entitled to perform.
  https://www.gesetze-im-internet.de/urhg/__69d.html
- § 69e UrhG: decompilation for interoperability is subject to specific necessity, availability and use restrictions; not a general authentication exception.
  https://www.gesetze-im-internet.de/urhg/__69e.html
- § 69f(2) UrhG addresses means solely intended to facilitate unauthorized removal or circumvention of software protection mechanisms; applicability is fact-dependent.
  https://www.gesetze-im-internet.de/urhg/__69f.html
- § 69g(2) UrhG invalidates contractual terms conflicting with specified statutory exceptions, including § 69d(2)-(3) and § 69e.
  https://www.gesetze-im-internet.de/urhg/__69g.html
- EU Software Directive 2009/24/EC, particularly Articles 5, 6 and 8, provides the corresponding EU framework.
  https://eur-lex.europa.eu/eli/dir/2009/24/oj
- §§ 276(3), 307 and 309 no. 7 BGB constrain prospective liability limitations and unfair standard terms. §§ 327 ff. BGB may apply to qualifying consumer digital-product contracts, including certain personal-data arrangements; § 327s protects mandatory rights. Applicability depends on the actual distribution model.
  https://www.gesetze-im-internet.de/bgb/__276.html
  https://www.gesetze-im-internet.de/bgb/__307.html
  https://www.gesetze-im-internet.de/bgb/__309.html
  https://www.gesetze-im-internet.de/bgb/__327s.html
- Article 6 of Rome I (Regulation (EC) No 593/2008) preserves applicable mandatory consumer protections despite certain choices of law.
  https://eur-lex.europa.eu/eli/reg/2008/593/oj

## 5. Unresolved interpretations
The reviewed policies support independent tools and authorized private use, but do not explicitly settle all of the following:
- Whether one entitlement covers multiple full game clients with distinct simulated identities operated simultaneously by one individual.
- Whether supplying placeholders without any initial account verification constitutes prohibited circumvention, even for a paying customer.
- Whether particular historical unmigrated purchases retain enforceable local-use rights under the original contract and mandatory law.

The server guideline's reference to licensed users does not expressly impose a per-process license rule. Its wording likewise does not establish permission for unlimited concurrent unauthenticated clients. Offline-mode server functionality and split-screen mods are relevant technical analogies, not independent legal grants. Statutory testing rights are conditional on authorized operations and do not automatically settle these questions.

## 6. Release checklist (developer guidance, not a grant of game rights)
- [ ] Identify actual copyright holder and publish a distinctive project name and contact method if releasing publicly.
- [ ] Confirm no proprietary game files or other unauthorized materials are bundled.
- [ ] Retain dependency-specific licenses and inventory any distributed third-party files.
- [ ] Present LICENSE.md and TERMS_OF_USE.md and permit decline.
- [ ] Implement authorized entitlement verification and verify allowed offline behavior; restrict unauthenticated test sessions to demonstrably authorized uses.
- [ ] Isolate LAN tests; avoid public unauthenticated access and account impersonation.
- [ ] Review applicable current terms and release-specific design with qualified counsel before public distribution, especially for unresolved authentication and concurrency issues.

This notice is informational, not legal advice or a statement of endorsement. It reflects the reviewed policies and the described implementation, not an executed technical audit. The documents do not themselves eliminate legal risk.
