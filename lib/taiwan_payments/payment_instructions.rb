# frozen_string_literal: true

module TaiwanPayments
  # Where and how the customer pays when the method is not instant. Every
  # provider's "payment code issued" callback is read into this one shape.
  #
  # @!attribute payment_method [Symbol] :atm, :cvs or :barcode
  # @!attribute bank_code [String, nil] ATM: bank to transfer to
  # @!attribute virtual_account [String, nil] ATM: account to transfer to
  # @!attribute payment_no [String, nil] CVS: code typed into the store kiosk
  # @!attribute barcodes [Array<String>] BARCODE: three barcode segments
  # @!attribute expires_at [Time, nil] payment deadline
  PaymentInstructions = Data.define(:payment_method, :bank_code, :virtual_account, :payment_no, :barcodes, :expires_at)
end
