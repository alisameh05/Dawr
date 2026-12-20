import js from "@eslint/js";
import tseslint from "typescript-eslint";

export default tseslint.config(
  {
    ignores: ["lib/**", "node_modules/**", "coverage/**"],
  },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: ["**/*.ts"],
    rules: {
      "@typescript-eslint/no-unused-vars": [
        "error",
        {
          argsIgnorePattern: "^_",
          varsIgnorePattern: "^_",
        },
      ],
    },
  },
  // AD-11: shared/ must stay pure and cannot depend on commands, timers, scheduled work, or integrations.
  {
    files: ["**/shared/**/*.ts"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              group: [
                "**/commands",
                "**/commands/**",
                "**/timers",
                "**/timers/**",
                "**/scheduled",
                "**/scheduled/**",
                "**/integrations",
                "**/integrations/**",
                "firebase-admin",
                "firebase-functions/v2/scheduler",
                "firebase-functions/v2/tasks",
                "nodemailer",
              ],
              message:
                "AD-11: shared/ must stay pure and cannot depend on commands, timers, scheduled work, or integrations.",
            },
          ],
        },
      ],
    },
  },
  // AD-11: integrations/ may only import shared/ internally and must not write domain state or depend on commands/workers.
  {
    files: ["**/integrations/**/*.ts"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          paths: [
            {
              name: "firebase-admin",
              message:
                "AD-11: integrations/ may only consume shared/ internally and must not write Firestore domain state or import commands/timers/scheduled.",
            },
          ],
          patterns: [
            {
              group: [
                "**/commands",
                "**/commands/**",
                "**/timers",
                "**/timers/**",
                "**/scheduled",
                "**/scheduled/**",
                "firebase-admin/*",
                "!firebase-admin/messaging",
                "@google-cloud/firestore",
                "firebase-functions/v2/https",
                "firebase-functions/v2/scheduler",
                "firebase-functions/v2/tasks",
              ],
              message:
                "AD-11: integrations/ may only consume shared/ internally and must not write Firestore domain state or import commands/timers/scheduled.",
            },
          ],
        },
      ],
    },
  },
  // AD-11: commands/, timers/, and scheduled/ may consume shared/ and integrations/, without cross-importing each other.
  {
    files: ["**/commands/**/*.ts"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              group: ["**/timers", "**/timers/**", "**/scheduled", "**/scheduled/**"],
              message:
                "AD-11: commands/ may consume shared/ and integrations/ only, not timers/ or scheduled/.",
            },
          ],
        },
      ],
    },
  },
  {
    files: ["**/timers/**/*.ts"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              group: ["**/commands", "**/commands/**", "**/scheduled", "**/scheduled/**"],
              message:
                "AD-11: timers/ may consume shared/ and integrations/ only, not commands/ or scheduled/.",
            },
          ],
        },
      ],
    },
  },
  {
    files: ["**/scheduled/**/*.ts"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              group: ["**/commands", "**/commands/**", "**/timers", "**/timers/**"],
              message:
                "AD-11: scheduled/ may consume shared/ and integrations/ only, not commands/ or timers/.",
            },
          ],
        },
      ],
    },
  },
);
