// Where updates come from. Nothing else says so, and nothing at run time can change it: no setting, no variable of the environment.
// A trial or a check of updating is another program, built by `tools/trial.py` with another one of these files.
#define LATEST_RELEASE @"https://api.github.com/repos/nathanhoulamy/hyssop/releases/latest"
// with the version, twice
#define IMAGE_OF_RELEASE @"https://github.com/nathanhoulamy/hyssop/releases/download/v%1$@/Hyssop-%1$@.dmg"
#define PAGE_OF_RELEASE @"https://github.com/nathanhoulamy/hyssop/releases/tag/v%@"
// The application in the image.
#define NAME_IN_IMAGE @"Hyssop.app"
