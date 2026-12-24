// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// App name, version and the links shown under About.
/// A link that is left empty is not shown.
library;

const appName = 'Worthly';
const appVersion = '1.5.0';

/// Where the source code lives.
const sourceCodeUrl = 'https://github.com/RajasJoshi/Worthly';

/// Where people report problems.
const reportProblemUrl = 'https://github.com/RajasJoshi/Worthly/issues';

/// Where releases are published. The update check only offers downloads
/// and pages under this address. GitHub ignores case in owner and
/// repository names, so the check does too.
const releasesUrl = '$sourceCodeUrl/releases';

/// The same repository in GitHub's API, which the update check asks for
/// the latest release.
const releasesApiUrl = 'https://api.github.com/repos/RajasJoshi/Worthly';

const licenceName = 'Apache License 2.0';
const licenceUrl = 'https://www.apache.org/licenses/LICENSE-2.0';
const rateSourceUrl = 'https://frankfurter.dev';
