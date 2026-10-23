module Api
  module V1
    class AuthController < ApplicationController
      skip_before_action :authenticate_user!, only: :login

      # POST /api/v1/auth/login  { username, password }
      def login
        result = Auth::LoginService.call(username: params.require(:username), password: params.require(:password), request: request)
        render json: { data: { token: result.token, expires_at: result.session.expires_at.iso8601, user: UserSerializer.new(result.user).as_json } }
      end

      # DELETE /api/v1/auth/logout
      def logout
        current_session.revoke!('logout')
        audit!('auth.logout', current_user)
        head :no_content
      end

      # GET /api/v1/auth/me
      def me
        render_data(current_user, UserSerializer)
      end

      # POST /api/v1/auth/change_password  { current_password, new_password }
      def change_password
        unless current_user.authenticate(params.require(:current_password))
          raise UnprocessableError, 'Your current password is incorrect.'
        end

        current_user.update!(password: params.require(:new_password), must_change_password: false)
        audit!('auth.password_changed', current_user)
        render_data(current_user, UserSerializer)
      end
    end
  end
end
