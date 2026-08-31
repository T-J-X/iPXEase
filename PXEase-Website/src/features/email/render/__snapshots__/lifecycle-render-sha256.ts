import type { EmailTemplateId } from "../../templates/template-types";

/**
 * SHA-256 of JSON.stringify(RenderedEmail) for each synthetic preview using
 * React 19.2.8, React Email 6.9.3 and @react-email/render 2.1.0.
 */
export const EXPECTED_RENDER_SHA256 = {
  email_verification_requested: "641041f59d2cc0d04f6df6fd947a7cccf52bd8e942a4ac3f9ef9c03eadbfb2b5",
  password_reset_requested: "9ad419d571501869e787054b3dda9262a1f82cf7330b6df248318947c07aa345",
  password_reset_completed: "b2ae01ecfea7ced91992c67eacfe1f7bf856f6e286ec9692194242ca5183a299",
  password_changed: "e3a695649b025f8d06b9fc5b907c15c4921357da6ae67acefa08bf8cdef23922",
  email_change_requested: "507583145696c16048ccbe777b275bd2e882129700dad12895d9043e327f3049",
  email_changed: "3f374cd50c07154f39b6fa4a0fb66dcc825972d3b201a26ebb359f07cc697a36",
  passkey_added: "b9e703f97b6c38116cd4f106b07f6fdddb45dbdfae41a364d04eb8298fabdcb9",
  passkey_removed: "303822fa7e572b822e3d76fe3fc7f21dd03380a72e0f0f8a316be546407bc6ad",
  mfa_enabled: "5e5dff9abd386673f4d50f1af8a3a900acf7043a84fb801a95886d87dcb20f7d",
  mfa_disabled: "3016bb4258c6bbbb94892c1041ab3b50c12c4ccc8ee1458608d638b37df5b2a0",
  recovery_codes_regenerated: "2652af3a09e02216f11881eb734afd4c0cf5885286e4e30317842096e9113742",
  recovery_code_used: "673d0cdceae07363a5c5af147a83827a8ddd69b500500458d9499d192085c79e",
  suspicious_sign_in: "243b6137d6c26408b87144c5fb052e251b44179440d4576a063278e87a7b0de2",
  sessions_revoked: "56e53e9a97fe88e3a1e19a9ca7668604893d85a9c0783d2aed86b76c10397bd0",
  organisation_invitation_created:
    "aa5cea7e29d0d098e2921043f4edbd9d1ded6508b5a66a467a540353bb758dac",
  organisation_invitation_accepted:
    "1369eafd1ed5b58061771c6735156b2fb1fc57a725f2bf4eb3a33677b4dd633a",
  organisation_invitation_revoked:
    "37bf453039b7dfc767008fccf0fd89d7cf3c986a7c8a07f8d0e5006a1ac4518a",
  organisation_member_role_changed:
    "4565ac84bbce684a3b9f8a6e14856c3165e615bd09218f820af7ac4a5e8a05c3",
  organisation_member_removed: "4c10eac0a469b69678572e5a7421aa673e6a0e7853da794afe28f4de563337c0",
  organisation_ownership_transferred:
    "4be8397f23534ea77e928e5b4dfa062aa67e164044f90ddffa9ef1cc5f510a8c",
  purchase_confirmed: "33bae0754bef42448f8bde4c229c79282d1230f5ae4c2f1d46fd29ed947ddaee",
  licence_provisioning_delayed: "60bbbdce1c0757c25b7d88211414983c7568d9e16591413fa9bc1e87b32de502",
  licence_provisioned: "89b97ea83ce836406f9ef1419fbe194ae1ad333a85edeb09b6cacef86858a41f",
  subscription_renewal_upcoming: "a87b29c76f300df306b0d57c2aa1e74465364fc456506b56a4aeba118bd333d5",
  subscription_renewed: "8b1cd598f9d63280e0fc413530a17535d146697788bb11e8343aa85132defa30",
  subscription_past_due: "e63832059964ee087c86011cda106873a6794cd4375b452fcdbb69c3565db096",
  subscription_cancellation_scheduled:
    "b0c8d10bdeff8ecaa90b032a3a6c9168ac8358f9d6dc05d501c556d491c00406",
  subscription_cancelled: "c4e09155f847b530588bb30afa53b6ef74a609441242355062246633e8e18a86",
  refund_processed: "3538260e097de561a66aeb705ee1e14b93e5c33ab65f92fab0d13c727be2267f",
  licence_rotated: "61a833d3bfe94be105a5c7f8af983cffd02d1a5f3e306ce764d394423f42fa48",
  licence_revoked: "1f1c4babf8ec16f173c5ad2d15e526124558ec0e98be27d07b7bf2c03382c24c",
  device_activated: "447eb9636bec00b30b958487fa71152dd1c08b93c39f865ca86ca0989e15bbe7",
  device_deactivated: "0575f6be4c450f9c9e6fba81e67a10c243be358826bde2ab739a4a6da2f7470d",
  release_available: "9f96799ba37daaa2546805149763673c5428b820fc46aaef6ee41a78ca7fa63c",
  download_ready: "3a0cc9deae10a08cdc4eed0d8c23bb42301cb801db39825f363ff90c4d9ab0b8",
  release_recalled: "86080b5602107371dcdab9852df87138a954424166deae45b1db15c849231600",
  support_request_acknowledged: "4bc06c7c82df6c9311940c1a8e86df81070659b78d1928c19a2c65a142faf781",
  marketing_double_opt_in_requested:
    "e503cbfa37bd24be9864e14aabffb070dccb3659f2010bb9154260a4ab564fed",
  marketing_preference_confirmed:
    "e5ea8e00b2529fc602728ad8663c70c3fa7bd36af95018bb8bae2c91191401cc",
} as const satisfies Readonly<Record<EmailTemplateId, string>>;
